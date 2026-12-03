Rails.application.routes.draw do
  # Authentication
  get "auth/google_oauth2/callback", to: "sessions#create"
  post "auth/google_oauth2/callback", to: "sessions#create"
  get "auth/failure", to: "sessions#failure"
  delete "logout", to: "sessions#destroy", as: :logout
  get "login", to: "sessions#new", as: :login
  get "pending", to: "sessions#pending", as: :pending_approval

  # Admin
  namespace :admin do
    resources :users, only: [ :index ] do
      member do
        patch :assign_role
        patch :deactivate
        patch :reactivate
      end
    end
    resources :imports, only: [ :new, :create ] do
      collection do
        post :preview
      end
    end
    resources :canned_responses, except: [ :show ]
    resource :settings, only: [ :edit, :update ]
  end

  # Prospects
  resources :prospects do
    member do
      patch :disqualify
      patch :convert
    end
  end

  # Proposals
  resources :proposals do
    member do
      patch :mark_won
      patch :mark_lost
      patch :mark_no_response
      patch :claim
      post :duplicate
      post :archive_document
    end
    get :client_context, on: :collection
  end

  # Tasks
  resources :tasks do
    member do
      patch :mark_done
      patch :cancel
      patch :reassign
    end
  end

  # Customers
  resources :customers do
    resources :contacts, only: [ :new, :create, :edit, :update, :destroy ]
  end

  # Search
  get "search", to: "search#index", as: :search

  # Pipeline
  get "pipeline", to: "pipeline#index", as: :pipeline

  # Conversations (Meta messaging PoC)
  resources :conversations, only: [ :index, :show ] do
    resources :messages, only: [ :create ]
    member do
      patch :assign
      patch :link
      get :linkable_search
      patch :close
      patch :reopen
      get :older_messages
    end
  end

  # API
  namespace :api do
    namespace :v1 do
      resource :contact, only: [ :create ]
    end
  end

  # Webhooks
  namespace :webhooks do
    get "meta", to: "meta#verify"
    post "meta", to: "meta#receive"
  end

  # Touchpoints
  resources :touchpoints, only: [ :create ]

  # System
  namespace :system do
    resources :deployments, only: [ :index ]
  end

  # Health check
  get "up" => "rails/health#show", as: :rails_health_check

  # Dashboard panels (Turbo Frame endpoints)
  get "dashboard/team_panel", to: "dashboard#team_panel"
  get "dashboard/mine_panel", to: "dashboard#mine_panel"

  # Root
  root "dashboard#index"
end
