# frozen_string_literal: true

require_relative "test_helper"

class CodeTest < Minitest::Test
  def test_what_is_rendered
    assert_references :render, "form", 'render "form"'
    assert_references :partial, "form", 'render partial: "form"'
    assert_references :partial, "tabs", '@above = { partial: "tabs" }'
    assert_references :template, "bills/show", 'render template: "bills/show"'
    assert_references :layout, "box", 'render(layout: "box") { "text" }'
    assert_references :partial, "line", 'render @bills, spacer_template: "line"'
  end

  def test_records
    assert_references :record, %w[bill], "render @bill"
    assert_references :record, %w[bills customer], "render @customer.bills"
    assert_references :record, %w[bills], "render partial: bills"
  end

  def test_conditions
    assert_references :render, { "a" => ["if paid?"], "b" => ["unless paid?"] }, 'paid? ? render("a") : render("b")'
    assert_references :render, { "a" => ["if paid?"], "b" => ["unless paid?"] }, 'render(paid? ? "a" : "b")'
    assert_references :render, { "a" => ["unless paid?"] }, 'render "a" unless paid?'
    assert_references :render, { "a" => ["if late?", "if admin?"] }, 'if late?; render "a" if admin?; end'
    assert_references :render, { "a" => ["if x"], "b" => ["if y"], "c" => ["unless y"] }, 'if x then render "a" elsif y then render "b" else render "c" end'
    assert_references :render, { "a" => ["if admin?"], "b" => ["unless admin?"] }, 'admin? && render("a"); admin? || render("b")'
    assert_references :render, { "a" => ['if kind is "x" or "y"'], "b" => [] }, 'case kind when "x", "y" then render("a") else render("b") end'
  end

  def test_names_that_are_only_known_when_the_page_runs
    assert_references :render, { "bills/*" => ["depends on kind"] }, 'render "bills/#{kind}"'
    assert_references :render, { "a" => ["if x"], "b" => ["unless x"] }, 'name = x ? "a" : "b"; render name'
    assert_references :render, %w[a b], 'name = "a"; render(name || "b")'
  end

  def test_calls
    assert_references :call, %w[paid? bill title helpers], "paid?(bill); helpers.title"
    assert_references :message, [%w[late_fee bill], %w[first bill]], "@bill.late_fee(1); Bill.first"
  end

  def test_texts
    assert_references :text, %w[bills.show.title], 't("bills.show.title")'
    assert_references :text, %w[.title], "t(:'.title')"
    assert_references :text, %w[roles.admin], 't("admin", scope: "roles")'
    assert_references :text, %w[a.b.c], "t(:c, scope: [:a, :b])"
    assert_references :text, { "roles.*" => ["depends on role"] }, 't(role, scope: "roles")'
    assert_references :text, { "roles.*.name" => ["depends on role.key"] }, 't("roles.#{role.key}.name")'
    assert_references :text, [], 't(key); t("#{key}"); t("#{group}.title")'
    assert_references :text, %w[date.formats.short time.formats.short], "l(day, format: :short)"
    assert_references :text, %w[activerecord.attributes.bill.amount], "Bill.human_attribute_name(:amount)"
  end

  def test_the_lines_of_a_condition
    code = parse("a\nif x\n  b\n  c\nelse\n  d\nend\n")

    assert_equal ["if x"], code.conditions_at([3])
    assert_equal ["if x"], code.conditions_at([3, 4])
    assert_equal ["unless x"], code.conditions_at([6])
    assert_empty parse('x ? "a" : "b"').conditions_at([1])
    assert_empty parse('name || "Nobody"').conditions_at([1])
    assert_empty code.conditions_at([1])
    assert_empty code.conditions_at([3, 6])
    assert_empty code.conditions_at([])
  end

  private

  def parse(ruby) = Eyeball::Code.new(Prism.parse(ruby).value)

  # +expected+ is a name, a list of names, or { name => conditions }.
  def assert_references(kind, expected, ruby)
    found = parse(ruby).references(kind)
    expected = [expected] if expected.is_a?(String) || kind == :record

    assert_equal expected, expected.is_a?(Hash) ? found.to_h { |reference| [reference.name, reference.conditions] } : found.map(&:name), ruby
  end
end
