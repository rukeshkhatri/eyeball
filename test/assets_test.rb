# frozen_string_literal: true

require_relative "test_helper"

class AssetsTest < Minitest::Test
  def setup
    @folder = File.realpath(Dir.mktmpdir("eyeball"))
    @assets = Eyeball::Assets.new(@folder, Eyeball::Sources.new(@folder))
  end

  def teardown
    FileUtils.remove_entry(@folder)
  end

  def test_the_selectors_of_changed_lines
    css = <<~CSS
      :root { --red: #c00 }
      /* .old { color: red } */
      .menu {
        color: red;
        &:hover { color: blue }
        td { color: green }
        .item { color: black }
        @media (min-width: 9px) { color: white }
      }
      h1, .title a { color: red }
      @keyframes spin {
        from { color: red }
        50.5% { color: blue }
      }
      @utility box { color: red }
      @theme inline { --blue: #00c }
    CSS

    { [1] => [":root"], [2] => [], [4] => [".menu"], [5] => [".menu"], [6] => [".menu"], [7] => [".item"], [8] => [".menu"], [10] => ["h1", ".title a"],
      [12] => [], [13] => [], [15] => [".box"], [16] => [":root"], [4, 7] => [".menu", ".item"] }.each do |lines, selectors|
      assert_equal selectors, @assets.selectors(css, lines).keys, "lines #{lines}"
    end
    assert_equal [":root", ".item", ".menu", "h1", ".title a", ".box"], @assets.selectors(css, nil).keys
  end

  def test_what_a_selector_needs
    assert_on_page ".bill", '<p class="bill">', "<p class='big bill'>", 'class="<%= "big" if big? %> bill"', "class=\"big\n  bill\"", 'class: "bill"', 'class: ["big", "bill"]', "%p.bill", ".big.bill"
    refute_on_page ".bill", '<p class="bills">', '<p class="the-bill">', '<p id="bill">', "@customer.bill"
    assert_on_page "#nav a", '<ul id="nav">', 'id: "nav"', "%ul#nav"
    assert_on_page "table > td:not(:last-child)", "<td>", '<td class="x">', "tag.td(1)", "content_tag(:td, 1)", "%td"
    assert_on_page 'input[type="text"]:focus', "<input>"
    assert_on_page ":root", "<html>"
    assert_on_page "*", '<html lang="en">'
    assert_on_page "::highlight(search)", "<html>"
    assert_equal 2, @assets.selectors(".bill .total td {}", nil).values.first.size
  end

  def test_stimulus_controllers
    script = write("app/javascript/controllers/admin/date_picker_controller.js", "")

    assert_match pattern(script), 'data-controller="toggle admin--date-picker"'
    assert_match pattern(script), 'data: { controller: "admin--date-picker" }'
    assert_match pattern(script), 'data-action="click->admin--date-picker#open"'
    refute_match pattern(script), 'data-controller="date-picker"'
    refute_match pattern(script), 'data-controller="admin--date-picker-range"'
  end

  def test_a_component_that_no_template_mentions
    write "app/views/home/index.html.erb", '<%= react_component("Clock") %>'
    write "app/javascript/entrypoints/application.jsx", 'import App from "../App"'
    write "app/javascript/App.jsx", 'import Clock from "./Clock"'
    write "app/javascript/Clock.jsx", ""

    assert_match pattern("app/javascript/App.jsx"), '<%= vite_javascript_tag "application.jsx" %>'
    refute_match pattern("app/javascript/Clock.jsx"), '<%= vite_javascript_tag "application.jsx" %>'
    assert_match pattern("app/javascript/Clock.jsx"), 'react_component("Clock")'
  end

  def test_components
    write "app/views/bills/index.html.erb", "react_component('BillList') <bill-list> 'bills/BillList'"

    assert_match pattern("app/javascript/components/BillList.jsx"), 'react_component("BillList", bills: @bills)'
    assert_match pattern("app/javascript/bills/BillList/index.jsx"), 'react_component("bills/BillList")'
    refute_match pattern("app/javascript/bills/BillList.jsx"), 'react_component("customers/BillList")'
    assert_match pattern("app/javascript/elements/bill_list.js"), "<bill-list data-page='1'>"
  end

  def test_imports
    write "app/javascript/application.js", 'import "controllers"; const editor = () => import(/* webpackChunkName: "editor" */ "./editor")'
    write "app/javascript/editor/index.vue", 'import Field from "./field.vue"'
    field = write("app/javascript/editor/field.vue", "import {\n  format\n} from '@/lib/format'")
    format = write("app/javascript/lib/format.ts", "")
    write "app/javascript/controllers/price_controller.js", 'import { format } from "lib/format"'
    write "app/views/bills/index.html.erb", '<p data-controller="price">'

    assert_match pattern(field), '<%= vite_javascript_tag "application" %>'
    assert_match pattern(field), "<%= javascript_importmap_tags %>"
    refute_match pattern(field), '<%= vite_javascript_tag "admin" %>'
    assert_match pattern(format), 'data-controller="price"'
  end

  private

  def write(path, text)
    file = File.join(@folder, path)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, text)
    path
  end

  def assert_on_page(selector, *codes)
    codes.each { |code| patterns(selector).each { |pattern| assert_match pattern, code } }
  end

  def refute_on_page(selector, *codes)
    codes.each { |code| patterns(selector).each { |pattern| refute_match pattern, code } }
  end

  def pattern(path) = @assets.script(@assets.users(path))
  def patterns(selector) = @assets.selectors("#{selector} { color: red }", nil).fetch(selector)
end
