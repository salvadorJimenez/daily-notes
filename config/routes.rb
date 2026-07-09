# frozen_string_literal: true

Rails.application.routes.draw do
  devise_for :users, controllers: { registrations: 'users/registrations' }
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get 'up' => 'rails/health#show', as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # `authenticate_user!` in ApplicationController gates every request,
  # including this one — unauthenticated visits are redirected to the login
  # form automatically, so a single root route is enough.
  # App Shell (notes-core WU2) replaces the former home#index placeholder.
  root to: 'notes#index'

  # note-editor read-only (notes-core WU3).
  # block CRUD (notes-core WU4): `create` is nested under its note
  # (`POST /notes/:id/blocks`); `edit`/`update` are top-level, scoped by
  # `current_user.blocks.find` in the controller instead (design.md
  # "Routes": deep-nest for create only, shallow for members).
  # folder/note CRUD (notes-core WU5, spec: notes-crud): `POST
  # /folders/:id/notes` is deep-nested for create only (shallow, so it does
  # not also generate a redundant top-level alias since only :create is
  # nested); `confirm_delete` is a member route rendering the contents-aware
  # Delete Confirmation Dialog before the real `DELETE`.
  resources :folders, only: %i[create update destroy] do
    resources :notes, only: [:create], shallow: true
    member { get :confirm_delete }
  end

  resources :notes, only: %i[show update destroy] do
    resources :blocks, only: [:create]
    member { get :confirm_delete }
  end
  resources :blocks, only: %i[edit update]
end
