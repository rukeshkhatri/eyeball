class ApiController < ActionController::API
  def books
    render json: Book.all
  end
end
