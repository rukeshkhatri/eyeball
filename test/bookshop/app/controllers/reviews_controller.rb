class ReviewsController < ApplicationController
  def new
    @book = Book.find(params[:book_id])
    @kind = params[:kind] || "good"
  end

  def create
    redirect_to book_path(params[:book_id])
  end
end
