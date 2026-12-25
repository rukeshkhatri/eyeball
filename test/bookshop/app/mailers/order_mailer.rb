class OrderMailer < ActionMailer::Base
  layout "mailer"

  def confirmation
    @book = params[:book]
    mail(to: "reader@example.com", from: "shop@example.com", subject: "Your order")
  end
end
