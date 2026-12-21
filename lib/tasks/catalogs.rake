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
    version = "2.2.1"
    sha256 = "a885505f64f146289ce834aa818547446c34e074b7e7db850ca6fcb32f0eb63d"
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

  # Regenerates the bundled MyWhoosh catalog (docs/dev/CATALOGS.md §7) from a
  # local mywhoosh-data checkout. Both the release and its GeoJSON digest are
  # pinned; a mismatch refuses to write anything.
  #
  #   dip rails catalogs:mywhoosh MYWHOOSH_DATA=tmp/mywhoosh-data
  desc "Rewrite the bundled MyWhoosh catalog from the pinned mywhoosh-data release"
  task mywhoosh: :environment do
    version = "0.2.0"
    sha256 = "01d8bc3ff1975a08c367c9b9d9c4d6a0a1ac9ad4206decabed1dcb809dc02cf8"
    data_dir = ENV["MYWHOOSH_DATA"].presence or abort "catalogs:mywhoosh: MYWHOOSH_DATA is required"
    geojson_path = File.join(data_dir, "dist/mywhoosh.geojson")
    manifest = JSON.parse(File.read(File.join(data_dir, "manifest.json")))

    abort "catalogs:mywhoosh: manifest version does not match the pinned #{version}" unless manifest["version"] == version
    file = manifest["files"]&.find { |entry| entry["path"] == "dist/mywhoosh.geojson" }
    abort "catalogs:mywhoosh: manifest does not list dist/mywhoosh.geojson" unless file
    unless file["sha256"] == sha256
      abort "catalogs:mywhoosh: manifest digest #{file['sha256']} does not match the pinned #{sha256}"
    end
    digest = Digest::SHA256.file(geojson_path).hexdigest
    abort "catalogs:mywhoosh: GeoJSON digest #{digest} does not match the pinned #{sha256}" unless digest == sha256

    document = Allure::Catalogs::MyWhooshData.document(
      geojson: JSON.parse(File.read(geojson_path)), manifest:
    )
    destination = Rails.root.join("lib/allure/catalogs/my_whoosh.json")
    File.write(destination, "#{JSON.generate(document)}\n")
    kinds = document["courses"].group_by { it["kind"] }.transform_values(&:size)
    puts "catalogs:mywhoosh: wrote #{destination.relative_path_from(Rails.root)} " \
         "(#{kinds.map { |kind, count| "#{count} #{kind}s" }.join(', ')}, #{File.size(destination) / 1024} KB)"
  end
end
