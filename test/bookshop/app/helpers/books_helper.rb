module BooksHelper
  def stock_label(book)
    book.stock.zero? ? sold_out : t("shared.stock", count: book.stock)
  end

  def sold_out
    render("shared/sold_out")
  end

  def never_used
    "never"
  end
end
