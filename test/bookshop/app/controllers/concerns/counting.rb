module Counting
  private

  def count_books
    @count = Book.count
  end

  def small?
    Book.none?
  end
end
