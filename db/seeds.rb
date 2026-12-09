# frozen_string_literal: true

# This file should ensure the existence of records required to run the application in every environment (production,
# development, test). The code here should be idempotent so that it can be executed at any point in every environment.
# The data can then be loaded with the bin/rails db:seed command (or created alongside the database with db:setup).
#
# Example:
#
#   ["Action", "Comedy", "Drama", "Horror"].each do |genre_name|
#     MovieGenre.find_or_create_by!(name: genre_name)
#   end

# Development-only sample account so local work does not depend on remembering a
# hand-registered user. The password is public on purpose, so it must never be
# created outside development.
if Rails.env.development?
  dev_user = User.find_or_initialize_by(email: 'dev@example.test')
  dev_user.password = 'Test1234'
  dev_user.password_confirmation = 'Test1234'
  dev_user.skip_confirmation!
  dev_user.save!
end
