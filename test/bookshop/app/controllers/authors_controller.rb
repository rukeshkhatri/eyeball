class AuthorsController < ApplicationController
  layout :layout_for_author

  def index
    @authors = Author.all
  end

  def show
    @author = Author.find_by!(slug: params[:slug])
  end

  private

  def layout_for_author
    params[:print] ? "print" : "application"
  end
end
