# frozen_string_literal: true

require "digest"
require "net/http"
require "rubygems/package"
require "uri"
require "zlib"

namespace :catalogs do
  # Regenerates the bundled Zwift catalog (docs/dev/CATALOGS.md §7) from the
  # pinned `zwift-data` npm package. The result is committed under
  # lib/allure/catalogs/ and installed by db:seed; the application never
  # downloads catalog data at runtime. The tarball is pinned by SHA-256: a
  # mismatch means the package changed under the same version, and the task
  # refuses to write anything.
  #
  #   dip rails catalogs:zwift
  desc "Download the pinned zwift-data package and rewrite the bundled Zwift catalog"
  task zwift: :environment do
    version = "2.1.2"
    sha256 = "728ec89c491b52bb211a92d81b1c79d014c300b1b8717012130f28f32a4f7414"
    uri = URI("https://registry.npmjs.org/zwift-data/-/zwift-data-#{version}.tgz")

    response = Net::HTTP.get_response(uri)
    abort "catalogs:zwift: #{uri} answered #{response.code}" unless response.is_a?(Net::HTTPSuccess)
    digest = Digest::SHA256.hexdigest(response.body)
    abort "catalogs:zwift: #{uri} digest #{digest} does not match the pinned #{sha256}" unless digest == sha256

    Dir.mktmpdir("zwift-data") do |directory|
      Zlib::GzipReader.wrap(StringIO.new(response.body)) do |gzip|
        Gem::Package::TarReader.new(gzip).each do |entry|
          next unless entry.file?

          target = File.expand_path(entry.full_name, directory)
          abort "catalogs:zwift: unexpected path #{entry.full_name}" unless target.start_with?("#{directory}/")
          FileUtils.mkdir_p(File.dirname(target))
          File.binwrite(target, entry.read)
        end
      end

      document = Allure::Catalogs::ZwiftData.document(package_dir: File.join(directory, "package"), version:)
      destination = Rails.root.join("lib/allure/catalogs/zwift.json")
      File.write(destination, "#{JSON.generate(document)}\n")
      kinds = document["courses"].group_by { it["kind"] }.transform_values(&:size)
      puts "catalogs:zwift: wrote #{destination.relative_path_from(Rails.root)} " \
           "(#{kinds.map { |kind, count| "#{count} #{kind}s" }.join(', ')}, #{File.size(destination) / 1024} KB)"
    end
  end
end
