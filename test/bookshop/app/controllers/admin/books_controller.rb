class Admin::BooksController < Admin::BaseController
  def index
    @books = Book.all
  end

  def destroy
    Book.find(params[:id]).destroy!
    redirect_to admin_books_path
  end
end
