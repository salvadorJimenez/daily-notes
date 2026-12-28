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

  # folder/note CRUD (notes-core WU5, spec: notes-crud): `POST
  # /folders/:id/notes` is deep-nested for create only (shallow, so it does
  # not also generate a redundant top-level alias since only :create is
  # nested); `confirm_delete` is a member route rendering the contents-aware
  # Delete Confirmation Dialog before the real `DELETE`.
  # continuous-editor T7b (S5): the note's block routes (nested block
  # create/reorder and the shallow block edit/update) were REMOVED with the
  # old block UI — the note is one continuous document, so there are no
  # block CRUD endpoints anymore. The `blocks` TABLE and the Block model
  # stay (the irreversible discard step T7e/S8 needs them later).
  resources :notes, only: %i[show update destroy] do
    member { get :confirm_delete }
  end

  # Per-user UI preferences (notes-sidebar-improvements T5/S4, decision
  # L3/L10 "por usuario, solo notas, se puede reactivar"): a single `update`
  # endpoint writing ONLY the whitelisted preference columns for
  # `current_user`, then `redirect_back` — the sidebar re-renders
  # server-side on every request (SidebarNavigable), so the row context
  # menu reflects the new state. Singular `resource`: there is exactly one
  # preference record per session (the signed-in user).
  resource :preference, only: [:update]

  # Sidebar search box (notes-sidebar-improvements T7/S7, decision L3 "Caja
  # en el sidebar, busca en título y contenido"): `GET /search?q=...` answers
  # JSON with the ids of the matching notes; the sidebar's Stimulus search
  # controller fetches it on debounced input and filters the NOTAS tree in
  # place (T10/S12, no dropdown), so a singular `resource` with only :show is
  # the whole surface. Unauthenticated requests are rejected by
  # ApplicationController's blanket `authenticate_user!`.
  resource :search, only: [:show]

  # board-view (boards-core WU2, spec: board-view, boards-crud "Inline board
  # creation"/"Inline column creation" front-loaded here since a navigable
  # TABLEROS list needs a way to create boards). `create` for Columns is
  # nested under its Board (`POST /boards/:id/columns`); `create` for Tasks
  # is nested under its Column (`POST /columns/:id/tasks`) — both deep-nest
  # for create only, mirroring the folder/note nesting pattern above.
  # `update`/`destroy`/`confirm_delete` for boards/columns (boards-core WU4,
  # spec: boards-crud "Rename via Context Menu", "Contents-aware delete
  # confirmation copy") mirror the folder/note member routes above.
  #
  # column reorder (drag-and-drop-reorder WU3, spec: column-reorder,
  # reorder-persistence): `PATCH /boards/:board_id/columns/reorder` is a
  # collection route (renumbers the whole sibling scope from a synthetic
  # `ids[]` order, same shape as blocks#reorder above), nested alongside
  # `create` under its Board.
  resources :boards, only: %i[show create update destroy] do
    resources :columns, only: [:create], shallow: true do
      collection { patch :reorder }
    end
    # boards-redesign B5: a board's color labels, always reached through it.
    resources :labels, only: %i[create update destroy] do
      member { get :confirm_delete }
    end
    member { get :confirm_delete }
  end
  # task reorder (drag-and-drop-reorder WU4, spec: task-reorder,
  # reorder-persistence): `PATCH /columns/:column_id/tasks/reorder` is a
  # collection route (renumbers the whole sibling scope from a synthetic
  # `ids[]` order, same shape as blocks#reorder/columns#reorder above),
  # nested alongside `create` under its Column. `GET /columns/:id/tasks/new`
  # (boards-redesign B10) renders the creation dialog ("Más opciones").
  resources :columns, only: %i[update destroy] do
    resources :tasks, only: %i[new create], shallow: true do
      collection { patch :reorder }
    end
    member { get :confirm_delete }
  end

  # Task Detail modal (boards-core WU3, spec: task-detail). `show` loads the
  # form into the `task-detail-dialog` Turbo Frame; `update` is the explicit
  # Save (edit fields + Column move, design.md decision #4/#5); `destroy`
  # follows the same member `confirm_delete` -> `DELETE` two-step as
  # Folder/Note (design.md "reuses delete_confirmations/_dialog").
  #
  # cross-column drag move (drag-and-drop-reorder WU4, spec: task-reorder
  # "Tasks are drag-movable across columns of the same board"): `PATCH
  # /tasks/:id/move` is a member route (targets exactly one Task, carrying
  # the destination `column_id` + the destination scope's `ids[]` order) —
  # a second, drag-based path alongside `update`'s modal Column-select move.
  resources :tasks, only: %i[show update destroy] do
    member do
      get :confirm_delete
      patch :move
    end
  end
end
