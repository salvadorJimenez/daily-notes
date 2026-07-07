# frozen_string_literal: true

require 'rails_helper'

# Smoke spec proving the freshly scaffolded app boots end-to-end: routes
# resolve, the controller stack runs, and the database connection required
# by Rails to consider itself "up" is reachable. There is no application
# code to design here (Rails::HealthController ships with the framework)
# so this spec has no meaningful RED phase — it documents and locks in
# boot behavior for the rest of the scaffold (TDD resumes with real domain
# logic starting in PR2/PR3).
RSpec.describe 'Health check', type: :request do
  it 'reports the app is up with the green status page' do
    get '/up'

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('background-color: green')
  end

  it 'reports up as JSON when the client requests JSON' do
    get '/up', headers: { 'Accept' => 'application/json' }

    json = response.parsed_body

    expect(response).to have_http_status(:ok)
    expect(json['status']).to eq('up')
  end
end
