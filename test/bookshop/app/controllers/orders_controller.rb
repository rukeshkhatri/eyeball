class OrdersController < ApplicationController
  def show
    render plain: params[:order_code]
  end
end
