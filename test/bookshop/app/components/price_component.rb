# Works like a ViewComponent: a class with a template next to it.
class PriceComponent
  def initialize(book)
    @book = book
  end

  def render_in(_view)
    ERB.new(File.read("#{__dir__}/price_component.html.erb")).result(binding).html_safe
  end
end
