Rails.application.routes.draw do
  root "home#index"
  resources :books, except: :destroy do
    resources :reviews, only: %i[new create]
  end
  resources :authors, param: :slug, only: %i[index show]
  namespace :admin do
    resources :books, only: %i[index destroy]
  end
  get "orders/:order_code", to: "orders#show", as: :order
  get "api/books", to: "api#books"
  get "shop", to: redirect("/books")
end
