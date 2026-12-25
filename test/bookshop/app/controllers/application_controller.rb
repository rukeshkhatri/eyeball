class ApplicationController < ActionController::Base
  helper_method :shop_name

  private

  def shop_name
    "Bookshop"
  end
end
