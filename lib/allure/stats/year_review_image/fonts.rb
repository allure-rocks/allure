# frozen_string_literal: true

require "ffi"

module Allure
  module Stats
    module YearReviewImage
      # Hands the bundled Inter Bold to Fontconfig for this process, without
      # installing it: librsvg then finds it by family name. Registration adds
      # one application font to the current configuration, so other families,
      # `sans-serif` included, resolve as before.
      #
      # It runs at boot (config/initializers/year_review_fonts.rb) because
      # Pango keeps one font map per thread and never re-reads it: a thread
      # that drew text before the registration would not see Inter.
      #
      # Fontconfig is called directly. libvips' `text` operation with
      # `fontfile:` makes the same call, but swallows a failure and starts a
      # Pango thread that a forked Solid Queue worker would not inherit.
      module Fonts
        INTER = "Inter"
        FALLBACK = "DejaVu Sans"
        INTER_PATH = File.expand_path("../../../assets/fonts/inter/Inter-Bold.ttf", __dir__)

        module Fontconfig
          extend FFI::Library

          def self.add_font(path)
            unless respond_to?(:FcConfigAppFontAddFile)
              ffi_lib "libfontconfig.so.1"
              attach_function :FcConfigAppFontAddFile, [ :pointer, :string ], :int
            end
            # A nil configuration is the current one, the one Pango reads.
            public_send(:FcConfigAppFontAddFile, nil, path) == 1
          end
        end

        MUTEX = Mutex.new

        module_function

        # True once Inter is registered. A failure is logged and reported as
        # false, and the images are then drawn in the fallback family.
        def register(path = INTER_PATH)
          MUTEX.synchronize do
            next true if @registered

            added = File.file?(path) && Fontconfig.add_font(path)
            warn_unavailable("Fontconfig refused #{path}") unless added
            @registered = true if added
            added
          end
        rescue StandardError, LoadError => error
          warn_unavailable("#{error.class}: #{error.message}")
          false
        end

        def warn_unavailable(reason)
          Rails.logger&.warn("Year review images fall back to #{FALLBACK}: #{reason}") if defined?(Rails)
        end
        private_class_method :warn_unavailable
      end
    end
  end
end
