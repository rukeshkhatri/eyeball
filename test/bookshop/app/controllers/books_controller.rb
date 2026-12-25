class BooksController < ApplicationController
  before_action :find_book, only: %i[show edit update]

  def index
    @books = Book.all
  end

  def show
  end

  def new
    @book = Book.new
  end

  def edit
  end

  def create
    @book = Book.new(book_params)
    if @book.save
      redirect_to @book, notice: t(".saved")
    else
      render :new, status: 422
    end
  end

  def update
    @book.update(book_params) ? redirect_to(@book) : render(:edit, status: 422)
  end

  private

  def find_book
    @book = Book.find(params[:id])
  end

  def book_params
    params.require(:book).permit(:title, :price, :author_id)
  end
end
