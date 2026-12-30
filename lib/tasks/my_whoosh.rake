# frozen_string_literal: true

namespace :my_whoosh do
  # Feasibility check for docs/dev/REMOTE-IMPORTS.md against a real MyWhoosh
  # account. Writes nothing to the database and never prints the password, the
  # access token or the refresh token.
  #
  #   dip sh
  #   TOKEN_FILE=tmp/my-whoosh-probe.json DOWNLOAD=1 bin/rails my_whoosh:probe
  #   ACTIVITY_ID=<id> DOWNLOAD=1 bin/rails my_whoosh:probe
  #
  # `dip rails` does not forward arbitrary host environment variables; set
  # them inside the container shell.
  #
  # With TOKEN_FILE the access token is kept in that file (mode 0600,
  # development only, delete it afterwards) and later runs skip the sign-in —
  # which also measures how long the token really lives. A dead stored token
  # falls back to the sign-in prompt.
  #
  # DOWNLOAD=1 downloads one activity's original file and reports what the
  # parser made of it, reading by reading. ACTIVITY_ID chooses the activity:
  # read the id from the listing, which prints every row of the first page, and
  # the probe looks the id up in every page its pagination step walks. Without
  # it the newest activity with a file is downloaded. An id the
  # listing does not return, or that carries no file, stops the probe with a
  # message instead of downloading another activity.
  desc "Sign in to MyWhoosh's web API and report each step (nothing stored)"
  task probe: :environment do
    require "io/console"
    require "tempfile"

    my_whoosh = Allure::MyWhoosh
    step = ->(label) { puts "\n== #{label}" }
    secret = ->(value) { value.to_s.empty? ? "absent" : "present (#{value.to_s.length} chars)" }
    moment = lambda do |time|
      time ? "#{time.utc.iso8601} (#{((time - Time.now) / 3600.0).round(1)} h)" : "unknown"
    end
    # The answer's own fields, never a token or the password: what a refused
    # sign-in asks for next is the point of the probe.
    dump = lambda do |body|
      next unless body.is_a?(Hash)

      body.each do |key, value|
        next if key.to_s.match?(/token|password|authorization|secret/i)
        next if value.is_a?(Hash) || value.is_a?(Array)

        puts "    #{key}: #{value.inspect}"
      end
    end

    token_file = ENV["TOKEN_FILE"].presence&.then { |name| Rails.root.join(name) }
    stored = token_file&.exist? ? JSON.parse(token_file.read) : {}
    # MyWhoosh approves a new device once by e-mail (release 6.3, LoginType 6)
    # and recognises it by DeviceId, so the probe keeps one id across runs.
    device_id = ENV["DEVICE_ID"].presence || stored["device_id"] || SecureRandom.uuid
    save = lambda do |tokens, user_agent|
      next unless token_file

      File.write(token_file, JSON.generate(
        access_token: tokens.access_token,
        refresh_token: tokens.refresh_token,
        whoosh_id: tokens.whoosh_id,
        device_id: tokens.device_id || device_id,
        user_agent:,
        saved_at: Time.now.utc.iso8601
      ), perm: 0o600)
      File.chmod(0o600, token_file)
    end

    http = my_whoosh::Http.new
    auth = my_whoosh::Auth.new(http:)
    tokens = nil
    puts "Device id: #{device_id}"

    if stored.any?
      step.call("Reusing the token stored in #{token_file.relative_path_from(Rails.root)} (no sign-in)")
      puts "  access token: #{secret.call(stored['access_token'])}; saved #{stored['saved_at']}; " \
           "user agent #{stored['user_agent'].inspect}"
      puts "  expires at #{moment.call(my_whoosh::Auth.jwt_expires_at(stored['access_token']))}"
      begin
        client = my_whoosh::Client.new(access_token: stored["access_token"], whoosh_id: stored["whoosh_id"], http:)
        client.verify!
        puts "  accepted by the activity listing"
        tokens = my_whoosh::Auth::Tokens.new(
          access_token: stored["access_token"], refresh_token: stored["refresh_token"],
          whoosh_id: stored["whoosh_id"], device_id: stored["device_id"],
          expires_at: my_whoosh::Auth.jwt_expires_at(stored["access_token"]), raw: {}
        )
      rescue my_whoosh::Error::SessionExpired => error
        puts "  refused: #{error.message} — signing in again"
      end
    end

    if tokens.nil?
      email = ENV["MY_WHOOSH_EMAIL"].presence
      password = ENV["MY_WHOOSH_PASSWORD"].presence
      if email.nil? || password.nil?
        unless STDIN.tty?
          abort "Set MY_WHOOSH_EMAIL and MY_WHOOSH_PASSWORD inside the container, or run from an interactive shell."
        end
        email ||= (print("MyWhoosh e-mail: ") || STDIN.gets&.chomp).to_s
        password ||= STDIN.getpass("MyWhoosh password: ")
      end
      abort "A MyWhoosh e-mail and a password are required." if email.empty? || password.empty?

      step.call("Sign-in (POST #{my_whoosh::Auth::LOGIN_PATH}, platform #{my_whoosh::Auth::PLATFORM}, device #{device_id})")
      begin
        tokens = auth.sign_in(email:, password:, device_id:)
      rescue my_whoosh::Error::InvalidCredentials, my_whoosh::Error::DeviceApproval => error
        if error.payload
          puts "  refused; the answer asks for:"
          dump.call(error.payload)
          if error.payload["LoginType"].to_s == "6" || error.payload["Message"].to_s.match?(/device trust/i)
            puts "\n  A new device needs an e-mail approval. Open the MyWhoosh e-mail sent to #{email},"
            puts "  approve the device, then run the probe again with the same device:"
            puts "    DEVICE_ID=#{error.payload['DeviceId'].presence || device_id} bin/rails my_whoosh:probe"
          end
        end
        raise
      ensure
        password = nil
      end
      puts "  access token: #{secret.call(tokens.access_token)}; refresh token: #{secret.call(tokens.refresh_token)}"
      puts "  whoosh id: #{tokens.whoosh_id.inspect}; expires at #{moment.call(tokens.expires_at)}"
      answer = tokens.raw.reject { |key, _| key.match?(/token|authorization/i) }
      answer.each do |key, value|
        next if value.is_a?(Hash) || value.is_a?(Array)

        puts "  answer #{key}: #{value.inspect}"
      end
      save.call(tokens, http.user_agent)
    end

    if tokens.refresh_token
      step.call("Does a refresh token buy a new access token? (endpoints MyWhoosh does not document)")
      candidates = [
        [ :post_login, "/http-service/api/refresh-token", { "RefreshToken" => tokens.refresh_token } ],
        [ :post_login, "/http-service/api/login", { "RefreshToken" => tokens.refresh_token, "Platform" => my_whoosh::Auth::PLATFORM,
                                                    "Action" => 1002, "CorrelationId" => SecureRandom.uuid,
                                                    "DeviceId" => SecureRandom.uuid, "Authorization" => "" } ],
        [ :post_api, "/v2/rider/profile/refresh-token", { "RefreshToken" => tokens.refresh_token } ],
        [ :post_api, "/v2/auth/refresh-token", { "RefreshToken" => tokens.refresh_token } ]
      ]
      candidates.each do |verb, path, body|
        response = http.public_send(verb, path, body, headers: { "Accept" => "application/json" })
        refreshed = response.json.is_a?(Hash) && (response.json["AccessToken"] || response.json["accessToken"]).to_s
        puts "  #{path} → HTTP #{response.status}#{refreshed && !refreshed.empty? ? ' — REFRESH WORKS' : ''}"
      rescue my_whoosh::Error => error
        puts "  #{path} → #{error.class.name.demodulize}: #{error.message}"
      end
    else
      step.call("No refresh token in the sign-in answer")
    end

    client = my_whoosh::Client.new(access_token: tokens.access_token, whoosh_id: tokens.whoosh_id, http:)

    step.call("Activity list (POST #{my_whoosh::Client::ACTIVITIES_PATH})")
    page = client.activities(page: 1)
    puts "  page 1: #{page.activities.size} rows; total pages #{page.total_pages.inspect}"
    page.activities.each do |activity|
      puts format("  %-24s %-19s %-10s file %-8s %9s  %s",
                  activity.id, activity.started_at&.strftime("%F %T"), activity.sport_type.inspect,
                  activity.activity_file_id.present? ? "yes" : "no",
                  activity.distance_m ? "#{(activity.distance_m / 1000.0).round(1)} km" : "unknown",
                  activity.title)
    end

    step.call("Pagination and the activity cap")
    page_number = 1
    total = 0
    oldest = nil
    in_progress = []
    listed = []
    now = Time.current
    loop do
      current = page_number == 1 ? page : client.activities(page: page_number)
      rows = current.activities
      break if rows.empty?

      listed.concat(rows)
      total += rows.size
      oldest = [ oldest, rows.filter_map(&:started_at).min ].compact.min
      in_progress.concat(rows.select { |row| row.activity_file_id.blank? })
      in_progress.concat(rows.select do |row|
        row.started_at && row.started_at > now - 30.minutes && row.duration_s.to_f <= 60
      end)
      break if page_number >= (current.total_pages || my_whoosh::Client::MAX_PAGES) ||
               page_number >= my_whoosh::Client::MAX_PAGES

      page_number += 1
    end
    puts "  #{page_number} page(s), #{total} activities, oldest #{oldest&.utc&.iso8601}"
    puts "  rows that look like a ride still running: #{in_progress.size}" \
         "#{in_progress.any? ? " (#{in_progress.first(3).map { |row| "#{row.id} at #{row.started_at&.utc&.iso8601}" }.join(', ')})" : ''}"

    requested_id = ENV["ACTIVITY_ID"].presence
    activity =
      if requested_id && ENV["DOWNLOAD"].present?
        found = listed.find { |row| row.id == requested_id }
        if found.nil?
          abort "ACTIVITY_ID #{requested_id.inspect} matches none of the #{listed.size} activities " \
                "the listing returned; nothing was downloaded."
        end
        if found.activity_file_id.blank?
          abort "ACTIVITY_ID #{requested_id.inspect} carries no file; nothing was downloaded."
        end
        found
      elsif ENV["DOWNLOAD"].present?
        page.activities.find { |row| row.activity_file_id.present? }
      end

    if activity
      step.call("Activity download of #{activity.id}")
      Tempfile.create([ "my-whoosh-probe", ".bin" ], binmode: true) do |file|
        client.download_activity_file(activity.activity_file_id, io: file)
        detected_format = Allure::ImportFormat.detect(file)
        if detected_format.nil?
          puts "  #{file.size} bytes; the format is not recognised, so the file is not parsed. First bytes:"
          file.rewind
          puts "  #{file.read(200).inspect}"
          next
        end
        puts "  #{file.size} bytes; format #{detected_format.key}"
        track = detected_format.parser.parse(file)
        points = track.segments.flat_map(&:points)
        positioned = points.select(&:positioned?)
        started = points.filter_map(&:time).min
        puts "  creator: #{track.creator.inspect}; points: #{track.points_count}; " \
             "segments: #{track.segments.size}; laps: #{track.laps.size}"
        readings = {
          "elevation" => :elevation, "heart rate" => :heart_rate, "cadence" => :cadence,
          "power" => :power, "temperature" => :temperature
        }.map do |label, attribute|
          "#{label} #{points.count { |point| !point.public_send(attribute).nil? }}/#{points.size}"
        end
        puts "  readings: #{readings.join(', ')}"
        puts "  signal: #{track.activity_signals.map(&:value).join(', ').inspect}"
        puts "  start: #{started&.utc&.iso8601}; listed: #{activity.started_at&.utc&.iso8601}"
        if started && activity.started_at
          puts "  listed − file start: #{((activity.started_at - started) / 60).round} min"
        end
        if positioned.any?
          longitudes = positioned.map(&:longitude)
          latitudes = positioned.map(&:latitude)
          puts format("  bounds: lon %.4f..%.4f, lat %.4f..%.4f; first point %.5f, %.5f",
                      longitudes.min, longitudes.max, latitudes.min, latitudes.max,
                      positioned.first.longitude, positioned.first.latitude)
        else
          puts "  no position: an indoor recording"
        end
        detection = Allure::ActivityDetector.new.detect(track)
        puts "  detected sport: #{detection&.sport_slug.inspect} (#{detection&.source.inspect})"
        named_platform = Allure::Virtual::Platforms.for_creator(track.creator)
        puts "  platform named by the file alone: #{named_platform&.key.inspect}" \
             "#{' (none — expected for a GPX; the import connection names MyWhoosh itself)' if named_platform.nil?}"
        puts "  listed distance: #{activity.distance_m&.round} m; listed duration: #{activity.duration_s&.round} s"
        puts "  listed route: #{activity.route_name.inspect}; sport type: #{activity.sport_type.inspect}"
        drawn = track.segments.sum do |segment|
          segment.points.each_cons(2).sum do |a, b|
            Allure::Gpx::Geo.horizontal_distance(a.latitude, a.longitude, b.latitude, b.longitude)
          end
        end
        recorded = track.laps.filter_map(&:distance).sum
        puts "  drawn length: #{drawn.round} m; laps: #{track.laps.map { |lap| lap.distance&.round }.inspect}"
        if recorded.positive?
          puts "  recorded lap distance: #{recorded.round} m, so the calibration " \
               "#{drawn.round == recorded.round ? 'was applied' : 'left the positions alone'}"
        else
          puts "  no lap distance: the calibration stays fail-closed"
        end
      end
    elsif requested_id
      puts "\nACTIVITY_ID #{requested_id.inspect} is set but DOWNLOAD is not; no file was downloaded."
    end

    save.call(tokens, http.user_agent)
    puts "\nProbe succeeded."
  rescue Allure::MyWhoosh::Error => error
    abort "\nProbe failed: #{error.class.name.demodulize}: #{error.message}"
  end
end
