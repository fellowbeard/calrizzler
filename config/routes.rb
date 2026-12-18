Rails.application.routes.draw do
  namespace :api do
    namespace :v1 do
      post "login", to: "auth#login"
      post "register", to: "auth#register"
      post "auth/identify", to: "auth#identify"

      get "me", to: "users#me"
      get "calendar", to: "appointments#calendar"
      get "availability", to: "availability#index"
      get "search", to: "search#index"

      resource :dashboard, only: :show

      resources :clients, only: [:index, :show, :create, :update, :destroy]

      resource :account, only: [:show, :update] do
        patch :advance_onboarding
      end

      resources :working_hours, only: [:index, :create, :update, :destroy] do
        collection do
          put :replace
        end
      end

      resources :user_working_hours, only: [:update, :destroy]

      resources :availability_blocks, only: [:index, :create, :update, :destroy]

      resources :resources, only: [:index, :show, :create, :update, :destroy]

      resources :services, only: [:index, :show, :create, :update, :destroy] do
        collection do
          get :archived
        end

        member do
          patch :restore
        end
      end

      resources :appointments, only: [:index, :show, :create, :update, :destroy]

      resources :notes, only: [:index, :show, :create, :update, :destroy]

      resources :users, only: [:index, :show, :create, :update, :destroy] do
        member do
          patch :update_role
          patch :activate
        end

        resources :user_services, only: [:index, :show, :create, :update, :destroy]

        resources :user_working_hours, only: [:index, :create] do
          collection do
            put :replace
          end
        end
      end

      resources :user_invitations, only: [:index, :create] do
        collection do
          post :accept
        end
      end

      resources :password_resets, only: [:create] do
        collection do
          post :confirm
        end
      end
    end
  end
end
