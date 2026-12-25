# frozen_string_literal: true

require_relative "test_helper"
require "action_dispatch/testing/integration"

# Opens every page of the shop, and compares the templates that Rails renders with those that eyeball expects.
class TruthTest < ShopTest
  EVENTS = %w[render_template render_partial render_collection render_layout].map { |name| "#{name}.action_view" }

  def test_every_page
    Rails.application.reloader.reload!
    pages = Eyeball::Pages.new(Eyeball::Sources.new(SHOP)).all.select { |page| page.respond_to?(:controller) }
    address = Eyeball::Address.new(Eyeball::Log.new("no log"), "http://www.example.com")

    pages.each do |page|
      expected = page.pieces.select { |(file, method), _| method.nil? && file.to_s.start_with?("#{SHOP}/app/views/") }.to_h { |(file, _), use| [file, use.conditions] }
      rendered = rendered_by { ActionDispatch::Integration::Session.new(Rails.application).get(address.for(page)) }

      assert_empty rendered - expected.keys, "#{page.name} also renders"
      assert_empty expected.select { |file, conditions| conditions.empty? && file.end_with?("html.erb") }.keys - rendered, "#{page.name} doesn't render"
    end
    assert_equal 11, pages.size
  end

  private

  def rendered_by
    files = []
    subscribers = EVENTS.map { |event| ActiveSupport::Notifications.subscribe(event) { |*, payload| files << payload[:identifier] } }
    status = yield

    assert_equal 200, status
    files.select { |file| file.start_with?("#{SHOP}/") }.uniq
  ensure
    subscribers.each { |subscriber| ActiveSupport::Notifications.unsubscribe(subscriber) }
  end
end
