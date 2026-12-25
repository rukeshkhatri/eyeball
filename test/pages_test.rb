# frozen_string_literal: true

require_relative "test_helper"

# What changed, and the pages that show it.
class PagesTest < ShopTest
  def test_a_partial
    change "app/views/books/_form.html.erb", "text_field", "text_area"

    assert_output_of_look <<~TEXT
      2 pages use what changed since the last commit. Look at this one, --all lists the rest:

        http://localhost:3000/books/new
          books/_form
    TEXT
  end

  def test_all_pages
    change "app/views/books/_form.html.erb", "text_field", "text_area"

    assert_output_of_look <<~TEXT, all: true
      2 pages use what changed since the last commit:

        http://localhost:3000/books/new
          books/_form

        http://localhost:3000/books/1/edit
          books/_form
    TEXT
  end

  def test_several_changes
    change "app/views/shared/_navigation.html.erb", "Books", "Our books"
    change "app/views/authors/index.html.erb", "link_to", "link_to_if true,"
    change "app/controllers/reviews_controller.rb", '"good"', '"bad"'
    change "app/models/book.rb", "100", "200"
    write "lib/isbn.rb", "module Isbn\nend\n"
    write "test/models/book_test.rb", "class BookTest\nend\n"
    write "README.md", "A bookshop"

    assert_output_of_look <<~TEXT
      8 pages use what changed since the last commit. Look at these 2, --all lists the rest:

        http://localhost:3000/authors
          authors/index
          shared/_navigation

        http://localhost:3000/books/1/reviews/new
          reviews_controller.rb: new

      No page found for app/models/book.rb, lib/isbn.rb
    TEXT
  end

  def test_nothing_changed
    git "branch", "feature"

    assert_output_of_look "Nothing changed since feature.", "feature"
  end

  def test_nothing_to_look_at
    change "app/models/book.rb", "100", "200"

    assert_output_of_look "No page found that uses what changed since the last commit: app/models/book.rb"
    assert_output_of_look "No page found that uses config/application.rb", "config/application.rb"
  end

  def test_what_is_only_there_under_a_condition
    change "app/views/shared/_empty.html.erb", "<p>", "<p class='empty'>"

    assert_parts "http://localhost:3000/books" => ["shared/_empty  (if @books.empty?)"]
  end

  def test_lines_under_a_condition
    change "app/views/books/_book.html.erb", "Cheap!", "Very cheap!"

    assert_parts "http://localhost:3000/books" => ["books/_book  (if book.cheap?)"]
  end

  def test_a_name_that_is_only_known_when_the_page_runs
    change "app/views/reviews/_bad.html.erb", "wrong", "really wrong"

    assert_parts "http://localhost:3000/books/1/reviews/new" => ["reviews/_bad  (depends on @kind)"]
  end

  def test_a_template_that_the_address_names
    write "app/views/orders/terms.html.erb", "<p>Terms</p>"
    change "app/controllers/orders_controller.rb", "render plain: params[:order_code]", "render params[:order_code]"

    assert_parts "http://localhost:3000/orders/:order_code" => ["orders_controller.rb: show", "orders/terms  (depends on params)"]
  end

  def test_a_helper
    change "app/helpers/books_helper.rb", "count: book.stock", "count: book.stock + 1"

    assert_parts "http://localhost:3000/books" => ["books_helper.rb: stock_label"]
  end

  def test_a_partial_that_a_helper_renders
    change "app/views/shared/_sold_out.html.erb", "Sold out", "Gone"

    assert_parts "http://localhost:3000/books" => ["shared/_sold_out  (if book.stock.zero?)"]
  end

  def test_a_helper_of_a_controller
    change "app/controllers/application_controller.rb", "Bookshop", "The bookshop"

    assert_parts "http://localhost:3000/books" => ["application_controller.rb: shop_name"]
  end

  def test_what_runs_before_an_action
    change "app/controllers/books_controller.rb", "Book.find(params[:id])", "Book.where(id: params[:id]).first!"

    assert_parts("http://localhost:3000/books/1" => ["books_controller.rb: find_book"], "http://localhost:3000/books/1/edit" => ["books_controller.rb: find_book"], all: true)
  end

  def test_what_a_callback_asks
    change "app/controllers/concerns/counting.rb", "Book.none?", "Book.count < 2"

    assert_parts "http://localhost:3000/admin/books" => ["concerns/counting.rb: small?"]
  end

  def test_code_around_the_methods
    change "app/controllers/admin/base_controller.rb", ", unless: :small?", ""

    assert_parts "http://localhost:3000/admin/books" => ["admin/base_controller.rb"]
  end

  def test_comments_and_spaces
    change "app/helpers/books_helper.rb", "    render(", "    # A partial\n\n    render("

    assert_output_of_look "No page found that uses what changed since the last commit"
  end

  def test_the_layout_of_one_action
    change "app/views/layouts/front.html.erb", "front", "home"

    assert_parts "http://localhost:3000/" => ["layouts/front"]
  end

  def test_a_layout_that_a_method_picks
    change "app/views/layouts/print.html.erb", "print", "paper"

    assert_parts("http://localhost:3000/authors" => ["layouts/print  (if params[:print])"], "http://localhost:3000/authors/ramesh" => ["layouts/print  (if params[:print])"], all: true)
  end

  def test_a_component
    change "app/components/price_component.rb", "@book = book", "@book = book.dup"
    change "app/components/price_component.html.erb", "strong", "b"

    assert_parts "http://localhost:3000/books" => ["price_component", "price_component.rb: initialize"]
  end

  def test_a_method_of_a_model
    change "app/models/book.rb", "price < 10", "price < 5"

    assert_parts "http://localhost:3000/books" => ["book.rb: cheap?"]
  end

  def test_what_a_model_declares
    change "app/models/book.rb", "belongs_to :author", "belongs_to :author\n  scope :cheapest, -> { order(:price) }"
    change "app/models/author.rb", "has_many :books", "has_many :books, -> { order(:title) }"
    change "app/views/books/index.html.erb", "render @books", "render @books.cheapest"

    assert_parts "http://localhost:3000/authors/ramesh" => ["author.rb: books"], "http://localhost:3000/books" => ["book.rb: cheapest", "books/index"]
  end

  def test_a_file_with_several_languages
    write "config/locales/all.yml", "en:\n  shared:\n    empty: Nothing\nne:\n  shared:\n    empty: केही छैन\n"
    git "add", "."
    git "commit", "--quiet", "--message=Languages"
    change "config/locales/all.yml", "Nothing", "Not a thing"

    assert_parts "http://localhost:3000/books" => ["all.yml: shared.empty  (if @books.empty?)"]
  end

  def test_texts
    change "config/locales/en.yml", "All books", "Our books"
    change "config/locales/en.yml", "One left", "Only one left"
    write "config/locales/ne.yml", <<~YAML
      ne:
        books:
          index:
            title: सबै किताब
    YAML

    assert_parts "http://localhost:3000/books" => ["en.yml, ne.yml: books.index.title", "en.yml: shared.stock  (unless book.stock.zero?)"]
  end

  def test_the_text_of_a_label
    change "config/locales/en.yml", "Title", "Name"

    assert_parts "http://localhost:3000/books/new" => ["en.yml: activerecord.attributes.book.title"]
  end

  def test_a_text_whose_key_is_only_known_when_the_page_runs
    change "config/locales/en.yml", "Bad", "Terrible"

    assert_parts "http://localhost:3000/books/1/reviews/new" => ["en.yml: reviews.kinds.bad  (depends on @kind)"]
  end

  def test_many_texts
    write "config/locales/ne.yml", <<~YAML
      ne:
        activerecord: { attributes: { book: { title: शीर्षक, price: मूल्य } } }
        books: { index: { title: सबै किताब }, form: { save: सेभ } }
        shared: { empty: केही छैन, stock: { one: एउटा, other: "%{count} वटा" } }
        reviews: { kinds: { good: राम्रो, bad: नराम्रो } }
    YAML
    write "app/views/books/index.html.erb", <<~ERB
      <%= t("books.index.title") %>
      <%= t("books.form.save") %>
      <%= t("shared") if @books.any? %>
      <%= t("reviews") %>
    ERB

    assert_parts "http://localhost:3000/books" => ["books/index", "ne.yml: books.index.title, books.form.save, shared.empty and 3 more"],
                 "http://localhost:3000/books/new" => ["ne.yml: activerecord.attributes.book.title"]
  end

  def test_what_shows_after_a_form_is_sent
    change "config/locales/en.yml", "The book was saved.", "Saved."

    assert_parts "after POST /books" => ["en.yml: books.create.saved  (if @book.save)"]
  end

  def test_a_deleted_partial_that_is_still_rendered
    delete "app/views/shared/_errors.html.erb"

    assert_parts "http://localhost:3000/books/new" => ["shared/_errors: deleted, but still rendered  (if book.errors.any?)"]
  end

  def test_a_deleted_helper_that_is_still_called
    change "app/helpers/application_helper.rb", "page_title", "page_heading"

    assert_parts "http://localhost:3000/books" => ["application_helper.rb: page_title is deleted, but still called"]
  end

  def test_what_was_deleted_and_not_used
    change "app/helpers/books_helper.rb", "  def never_used\n    \"never\"\n  end\n", ""
    git "rm", "--quiet", "app/views/reviews/_good.html.erb"

    assert_output_of_look "No page found that uses what changed since the last commit: app/helpers/books_helper.rb"
  end

  def test_a_renamed_partial
    git "mv", "app/views/shared/_empty.html.erb", "app/views/shared/_nothing.html.erb"
    change "app/views/books/index.html.erb", "shared/empty", "shared/nothing"

    assert_parts "http://localhost:3000/books" => ["books/index  (if @books.empty?)", "shared/_nothing  (if @books.empty?)"]
  end

  def test_scripts
    change "app/javascript/lib/fade.js", "0", "0.5"

    assert_parts "http://localhost:3000/books" => ["lib/fade.js"]
  end

  def test_a_script_that_every_page_loads
    change "app/javascript/lib/clock.js", "1000", "2000"

    assert_output_of_look <<~TEXT
      8 pages use what changed since the last commit. Look at this one, --all lists the rest:

        http://localhost:3000/books
          lib/clock.js
    TEXT
  end

  def test_a_class_that_a_page_mentions
    write "app/models/discount.rb", <<~RUBY
      class Discount
        def initialize(book) = @book = book
        def percent = high? ? 50 : 10
        def high? = @book.stock > 99
        def report = "Nothing sold"
      end
    RUBY
    write "app/views/books/show.html.erb", "<%= Discount.new(@book).percent %>"
    git "add", "."
    git "commit", "--quiet", "--message=Discount"
    change "app/models/discount.rb", "Nothing", "None"

    assert_output_of_look "No page found that uses what changed since the last commit: app/models/discount.rb"

    change "app/models/discount.rb", "99", "9"
    change "app/models/discount.rb", "= @book = book", "= @book = book.reload"

    assert_parts "http://localhost:3000/books/1" => ["discount.rb: initialize, high?"]
  end

  def test_many_changes
    names = ("a".."n").to_a
    names.each { |name| write "app/views/home/_#{name}.html.erb", name }
    write "app/views/home/index.html.erb", names.map { |name| "<%= render '#{name}' %>" }.join
    write "app/assets/stylesheets/home.css", names.map { |name| "##{name} { color: red }" }.join("\n")
    git "add", "."
    git "commit", "--quiet", "--message=Home"
    names.each { |name| write "app/views/home/_#{name}.html.erb", "<p id='#{name}'>#{name}</p>" }
    write "app/assets/stylesheets/home.css", names.map { |name| "##{name} { color: blue }" }.join("\n")

    assert_parts "http://localhost:3000/" => ["home.css: #a, #b, #c and 11 more", *names.first(10).map { |name| "home/_#{name}" }, "and 4 more"]
  end

  def test_react_pages_of_inertia
    Object.const_set(:InertiaRails, Module.new).const_set(:StaticController, Class.new(ApplicationController))
    git "rm", "--quiet", "app/views/authors/index.html.erb"
    write "app/controllers/authors_controller.rb", <<~RUBY
      class AuthorsController < ApplicationController
        def index = render(inertia: { authors: Author.all })
        def show = render(inertia: "people/card", props: {})
      end
    RUBY
    change "config/routes.rb", 'get "shop"', "get \"about\", to: ->(_) {}, defaults: { component: \"about_us\" }\n  get \"shop\""
    write "app/javascript/pages/about_us.tsx", "<p>We sell books</p>"
    write "app/javascript/pages/authors/index.tsx", 'import { Price } from "@/components/price"'
    write "app/javascript/pages/people/card.tsx", "<p>Card</p>"
    write "app/javascript/components/price.tsx", "<p>Price</p>"
    git "add", "."
    git "commit", "--quiet", "--message=React"
    write "app/javascript/pages/people/card.tsx", "<div>Card</div>"
    write "app/javascript/components/price.tsx", "<b>Price</b>"
    write "app/javascript/pages/about_us.tsx", "<p>We love books</p>"

    assert_parts "http://localhost:3000/about" => ["pages/about_us.tsx"], "http://localhost:3000/authors" => ["components/price.tsx"],
                 "http://localhost:3000/authors/ramesh" => ["pages/people/card.tsx"]

    git "checkout", "--quiet", "."
    change "app/views/layouts/application.html.erb", "<body>", "<body class='wide'>"

    assert_includes look(all: true).to_s, "http://localhost:3000/authors\n    layouts/application"
  ensure
    Object.send(:remove_const, :InertiaRails)
  end

  def test_styles
    change "app/assets/stylesheets/books.css", "color: var(--red)", "color: red"
    change "app/assets/stylesheets/books.css", "bold", "normal"

    assert_parts "http://localhost:3000/books" => ["books.css: .book, .book .price"]
  end

  def test_a_class_that_a_script_adds
    change "app/assets/stylesheets/books.css", "display: block", "display: flex"

    assert_parts "http://localhost:3000/books" => ["books.css: .menu.open"]
  end

  def test_an_image
    change "app/assets/images/logo.svg", "0 0 1 1", "0 0 2 2"

    assert_parts "http://localhost:3000/" => ["logo.svg"]
  end

  def test_an_image_in_a_stylesheet
    change "app/assets/stylesheets/books.css", "color: var(--red)", "background: url('arrow.svg')"
    write "app/assets/images/arrow.svg", "<svg></svg>"
    git "add", "."
    git "commit", "--quiet", "--message=Arrow"
    write "app/assets/images/arrow.svg", "<svg><path/></svg>"

    assert_parts "http://localhost:3000/books" => ["arrow.svg: .book"]
  end

  def test_a_mail
    change "app/views/order_mailer/confirmation.html.erb", "Thanks", "Thank you"

    assert_parts "http://localhost:3000/rails/mailers/order_mailer/confirmation" => ["order_mailer/confirmation"]
  end

  def test_the_text_part_of_a_mail
    change "app/views/order_mailer/confirmation.text.erb", "Thanks", "Thank you"

    assert_parts "http://localhost:3000/rails/mailers/order_mailer/confirmation.txt" => ["order_mailer/confirmation.text"]
  end

  def test_other_formats
    change "app/views/admin/books/index.csv.erb", "title", "title,price"

    assert_parts "http://localhost:3000/admin/books.csv" => ["admin/books/index.csv"]

    change "app/views/admin/books/index.html.erb", "title", "price"

    assert_parts "http://localhost:3000/admin/books" => ["admin/books/index"], "http://localhost:3000/admin/books.csv" => ["admin/books/index.csv"]
  end

  def test_a_partial_with_a_format_of_its_own
    write "app/views/home/_logo.svg.erb", "<svg></svg>"
    write "app/views/home/index.html.erb", "<%= render 'logo', formats: :svg %>"

    assert_parts "http://localhost:3000/" => ["home/index", "home/_logo.svg"]
  end

  def test_a_file_in_public
    change "public/404.html", "Not found", "Not here"

    assert_parts "http://localhost:3000/404.html" => ["public/404.html"]
  end

  def test_the_pages_that_use_a_file
    assert_output_of_look <<~TEXT, "app/views/shared/_empty.html.erb"
      1 page uses app/views/shared/_empty.html.erb:

        http://localhost:3000/books
          shared/_empty  (if @books.empty?)
    TEXT
  end

  private

  # +expected+ is { link => lines below it }.
  def assert_parts(all: false, **expected)
    rows = look(all: all).to_s.split("\n\n").drop(1).reject { |row| row.start_with?("No page found") }

    assert_equal(expected, rows.to_h { |row| row.lines.map(&:strip).then { |link, *lines| [link, lines] } })
  end
end
