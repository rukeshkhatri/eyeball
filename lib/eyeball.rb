# frozen_string_literal: true

require "active_support"
require_relative "eyeball/version"
require_relative "eyeball/code"
require_relative "eyeball/sources"
require_relative "eyeball/views"
require_relative "eyeball/page"
require_relative "eyeball/pages"
require_relative "eyeball/changes"
require_relative "eyeball/assets"
require_relative "eyeball/texts"
require_relative "eyeball/part"
require_relative "eyeball/log"
require_relative "eyeball/address"
require_relative "eyeball/report"
require_relative "eyeball/output"

# Lists the pages that show what you changed.
module Eyeball
  # Something the user can put right. The command prints it without a backtrace.
  class Error < StandardError; end

  class << self
    # The pages that use what changed, or those that use the files in +arguments+. See Changes for these.
    def look(arguments = [], all: false, url: nil)
      changes = Changes.new(Rails.root, arguments)
      sources = Sources.new(Rails.root)
      parts = Parts.new(Rails.root, sources)
      found = changes.to_a.to_h { |change| [change, parts.of(change)] }
      address = Address.new(Log.new(Rails.root.join("log/development.log")), url)
      report = Report.new(Pages.new(sources), found.values.flatten, address)
      Output.new(report, address, changes, found, all: all)
    end

    # The class or module with that name. Nil if there is none, or if it can't be loaded here.
    def constant(name)
      found = name.safe_constantize
      found if found.is_a?(Module)
    rescue StandardError, LoadError
      nil
    end
  end
end
