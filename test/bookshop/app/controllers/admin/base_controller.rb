class Admin::BaseController < ApplicationController
  include Counting

  before_action :count_books, unless: :small?
end
