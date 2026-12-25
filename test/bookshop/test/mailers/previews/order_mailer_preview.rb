class OrderMailerPreview < ActionMailer::Preview
  def confirmation
    OrderMailer.with(book: Book.first).confirmation
  end
end
