# frozen_string_literal: true

require_relative "lib/eyeball/version"

Gem::Specification.new do |spec|
  spec.name = "eyeball"
  spec.version = Eyeball::VERSION
  spec.authors = ["Rukesh Khatri"]
  spec.summary = "Lists the pages of a Rails app that show what you changed, as links"
  spec.description = "You changed a partial, a helper or a text. Which pages do you have to look at now? This command reads the git " \
                     "diff, follows the code from every route to its templates, helpers, components, texts, styles and scripts, and " \
                     "prints the few links that show all of it."
  spec.homepage = "https://github.com/rukeshkhatri/eyeball"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"

  spec.metadata = {
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["lib/**/*.rb", "exe/*", "README.md", "CHANGELOG.md", "LICENSE.txt"]
  spec.bindir = "exe"
  spec.executables = ["eyeball"]

  spec.add_dependency "prism", ">= 0.19"
  spec.add_dependency "railties", ">= 7.1"
end
