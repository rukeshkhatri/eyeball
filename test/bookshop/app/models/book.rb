class Book < ApplicationRecord
  belongs_to :author

  def cheap?
    price < 10
  end

  def restock
    update!(stock: 100)
  end
end
