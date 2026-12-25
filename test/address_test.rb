# frozen_string_literal: true

require "socket"
require_relative "test_helper"
require "action_dispatch/testing/integration"

class AddressTest < ShopTest
  def test_records_from_the_database
    assert_equal "http://localhost:3000/books/1/edit", link("books#edit")
    assert_equal "http://localhost:3000/authors/ramesh", link("authors#show")
    assert_equal "http://localhost:3000/books/1/reviews/new", link("reviews#new")
  end

  def test_what_is_not_found_stays_open
    assert_equal "http://localhost:3000/orders/:order_code", link("orders#show")

    change "app/controllers/orders_controller.rb", "plain:", "body:"

    assert_empty look.links
  end

  def test_parts_of_other_records
    change "config/routes.rb", 'get "shop"', <<~RUBY.chomp
      get "books/:id/by/:author_slug", to: "orders#a"
      get "books/:title/:author", to: "books#b"
      get "gifts/:book_destroy/:destroy", to: "books#c"
      get "shop"
    RUBY
    Rails.application.reloader.reload!

    assert_equal "http://localhost:3000/books/:id/by/ramesh", link("orders#a")
    assert_equal "http://localhost:3000/books/Rivers/ramesh", link("books#b")
    assert_equal "http://localhost:3000/gifts/:book_destroy/:destroy", link("books#c")
    assert_equal 2, Book.count
  end

  def test_a_page_that_was_opened_before
    open "/books/2"
    open "/books/2/edit?tab=price"
    open "/books/3"

    assert_equal "http://localhost:3000/books/2", link("books#show")
    assert_equal "http://localhost:3000/books/2/edit?tab=price", link("books#edit")
  end

  def test_a_page_that_showed_the_changed_view
    open "/books/1/reviews/new?kind=bad"
    open "/books/2/reviews/new"
    change "app/views/reviews/_bad.html.erb", "wrong", "really wrong"

    assert_equal ["http://localhost:3000/books/1/reviews/new?kind=bad"], look.links
  end

  def test_a_view_that_is_only_known_from_the_log
    write "app/views/home/index.html.erb", '<%= render partial: %w[home box].join("/") %>'
    write "app/views/home/_box.html.erb", "Box"
    git "add", "."
    git "commit", "--quiet", "--message=Box"
    write "app/views/home/_box.html.erb", "New box"

    assert_empty look.links

    open "/"

    assert_equal ["http://localhost:3000/"], look.links
  end

  def test_requests_at_the_same_time
    File.write File.join(SHOP, "log/development.log"), <<~LOG
      Started GET "/books/1" for 127.0.0.1 at 2026-12-25 10:00:00 +0545
      Started GET "/books" for 127.0.0.1 at 2026-12-25 10:00:00 +0545
      Processing by BooksController#show as HTML
      Processing by BooksController#index as HTML
        Rendered books/_book.html.erb (Duration: 0.1ms | GC: 0.0ms)
      Completed 200 OK in 8ms (Views: 7.0ms)
      Completed 200 OK in 9ms (Views: 8.0ms)
    LOG
    log = Eyeball::Log.new(File.join(SHOP, "log/development.log"))

    assert_equal([["/books", nil]], log.for(page("books#index")).map { |request| [request.path, request.views] })
    assert_empty log.for(page("books#show")), "a path must not end up with the page of another request"
  end

  def test_requests_with_a_tag
    File.write File.join(SHOP, "log/development.log"), <<~LOG
      [aa] Started GET "/books/1" for 127.0.0.1 at 2026-12-25 10:00:00 +0545
      [bb] Started GET "/books" for 127.0.0.1 at 2026-12-25 10:00:00 +0545
      [aa] Processing by BooksController#show as HTML
      [bb] Processing by BooksController#index as HTML
      [aa]   Rendered books/_book.html.erb (Duration: 0.1ms | GC: 0.0ms)
      [bb] Completed 200 OK in 8ms (Views: 7.0ms)
      [aa] Completed 200 OK in 9ms (Views: 8.0ms)
    LOG

    assert_equal([["/books/1", ["books/_book"]]], Eyeball::Log.new(File.join(SHOP, "log/development.log")).for(page("books#show")).map { |request| [request.path, request.views] })
  end

  def test_other_formats
    write_log ["/admin/books.csv", "Admin::BooksController#index", "CSV", "admin/books/index.csv.erb"]

    assert_equal "http://localhost:3000/admin/books", link("admin/books#index")
    assert_equal "http://localhost:3000/admin/books.csv", link("admin/books#index", views: ["admin/books/index.csv"], format: "csv")
    assert_equal "http://localhost:3000/books/1.csv", link("books#show", format: "csv")
    assert_equal "http://localhost:3000/?format=csv", link("home#index", format: "csv")
  end

  def test_a_route_for_one_format
    change "config/routes.rb", 'get "shop"', <<~RUBY.chomp
      get "l", to: "books#index", format: "csv"
      get "shop"
    RUBY
    Rails.application.reloader.reload!

    assert_equal "http://localhost:3000/l", link("books#index", format: "csv")
    assert_equal "http://localhost:3000/books.rss", link("books#index", format: "rss")
    assert_equal "http://localhost:3000/books", link("books#index")
  end

  def test_an_account_in_front_of_all_paths
    write_log ["/acme/books", "BooksController#index", "HTML", "books/index.html.erb"], ["/acme", "HomeController#index", "HTML", "home/index.html.erb"]

    assert_equal "http://localhost:3000/acme/books", link("books#index")
    assert_equal "http://localhost:3000/acme", link("home#index")
    assert_equal "http://localhost:3000/acme/books/1", link("books#show")
  end

  def test_the_host
    assert_equal "https://shop.test/books", link("books#index", "https://shop.test/")

    with_mailer_host(host: "shop.test", protocol: "https") { assert_equal "https://shop.test/books", link("books#index") }
    with_mailer_host(host: "localhost", port: 4000) { assert_equal "http://localhost:4000/books", link("books#index") }
    with_mailer_host(host: "localhost:5000") { assert_equal "http://localhost:5000/books", link("books#index") }
  end

  def test_the_port_of_the_running_server
    skip "needs lsof" unless system("lsof", "-v", err: File::NULL)

    TCPServer.open("127.0.0.1", 0) do |server|
      write "tmp/pids/server.pid", Process.pid.to_s

      assert_equal "http://localhost:#{server.addr[1]}/books", link("books#index")
    end
    delete "tmp/pids/server.pid"
  end

  private

  def page(name)
    Eyeball::Pages.new(Eyeball::Sources.new(SHOP)).all.find { |page| page.name == name }
  end

  def link(name, host = nil, views: [], format: nil)
    Eyeball::Address.new(Eyeball::Log.new(File.join(SHOP, "log/development.log")), host).for(page(name), views, format)
  end

  def write_log(*requests)
    lines = requests.flat_map do |path, page, format, view|
      ["Started GET \"#{path}\" for 127.0.0.1 at 2026-12-25 10:00:00 +0545", "Processing by #{page} as #{format}", "  Rendered #{view} (Duration: 0.1ms | GC: 0.0ms)", "Completed 200 OK in 8ms"]
    end
    File.write File.join(SHOP, "log/development.log"), lines.join("\n")
  end

  def open(path)
    Rails.application.reloader.reload!
    ActionDispatch::Integration::Session.new(Rails.application).get(path)
  end

  def with_mailer_host(**options)
    config = Rails.application.config.action_mailer
    config.default_url_options = options
    yield
  ensure
    config.default_url_options = nil
  end
end
