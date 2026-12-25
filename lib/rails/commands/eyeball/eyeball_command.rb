# frozen_string_literal: true

require "rails/command"

module Rails
  module Command
    class EyeballCommand < Base # :nodoc:
      class_option :all, type: :boolean, desc: "List every page, not only the fewest that show all changes"
      class_option :open, type: :boolean, desc: "Open the links in the browser"
      class_option :url, type: :string, desc: "Where the app runs, if not on http://localhost:3000"

      desc "eyeball [BRANCH, COMMIT or FILES]", "List the pages that show what you changed"
      long_desc <<~TEXT
        Without an argument it takes what changed since your branch left main. On main it takes what isn't committed or pushed
        yet, or else the last commit. With a branch or a commit it takes what changed since then.

        With files or folders it lists all pages that use them, changed or not.
      TEXT
      def perform(*arguments)
        require "eyeball"
        boot_application!
        found = Eyeball.look(arguments, all: options[:all], url: options[:url])
        say found
        open_in_browser(found.links) if options[:open]
      rescue Eyeball::Error => e
        abort "eyeball: #{e.message}"
      end

      private

      # Ten at most, because nobody wants 200 tabs.
      def open_in_browser(links)
        opener = RbConfig::CONFIG["host_os"].include?("darwin") ? "open" : "xdg-open"
        links.first(10).each { |link| system(opener, link) || raise(Eyeball::Error, "couldn't run #{opener} to open the browser") }
      end
    end
  end
end
