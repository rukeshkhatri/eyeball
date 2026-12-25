require_relative "boot"
require "rails"
require "active_record/railtie"
require "action_controller/railtie"
require "action_mailer/railtie"

module Bookshop
  class Application < Rails::Application
    config.load_defaults Rails::VERSION::STRING.to_f
    config.eager_load = false
    config.enable_reloading = true
    config.secret_key_base = "only for tests"
    config.hosts.clear
  end
end
