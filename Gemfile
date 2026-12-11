# frozen_string_literal: true

source 'https://rubygems.org'

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem 'rails', '~> 8.1.3'
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem 'propshaft'
# Use postgresql as the database for Active Record
gem 'pg', '~> 1.1'
# Use the Puma web server [https://github.com/puma/puma]
gem 'puma', '>= 5.0'
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem 'importmap-rails'
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem 'turbo-rails'
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem 'stimulus-rails'
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem 'jbuilder'

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Flexible authentication solution for Rails with Warden [https://github.com/heartcombo/devise]
gem 'devise'

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem 'tzinfo-data', platforms: %i[windows jruby]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem 'solid_cable'
gem 'solid_cache'
gem 'solid_queue'

# Reduces boot times through caching; required in config/boot.rb
gem 'bootsnap', require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem 'kamal', require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem 'thruster', require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
# 2.x fixes critical RCE advisories (GHSA-jm85-wxjw-3vv5, GHSA-v99p-m5vm-fqqc); 1.x is unpatched.
gem 'image_processing', '~> 2.0'
# image_processing 2.x no longer pulls in an image backend; Active Storage variants use libvips (see Dockerfile).
gem 'ruby-vips', require: false

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem 'debug', platforms: %i[mri windows], require: 'debug/prelude'

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem 'bundler-audit', require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem 'brakeman', require: false

  # RuboCop cops for Rails idioms [https://github.com/rubocop/rubocop-rails]
  gem 'rubocop-rails', require: false

  # Detects N+1 queries and unused eager loading; raises in test so N+1s
  # fail specs instead of only warning in dev [https://github.com/flyerhzm/bullet]
  gem 'bullet'

  # RSpec for Rails [https://github.com/rspec/rspec-rails]
  gem 'rspec-rails'

  # Adds a schema comment block above each model class definition, and
  # keeps it in sync automatically after every migration. Rails 8 / Ruby
  # 3.4+ compatible fork of the unmaintained `annotate` gem
  # [https://github.com/eddyjaga/annotate_models-rails8]
  gem 'db-annotate', require: 'annotate'
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem 'web-console'

  # Deliver dev emails to the browser instead of sending them [https://github.com/ryanb/letter_opener]
  gem 'letter_opener'
end

group :test do
  # Test data builder, used instead of fixtures [https://github.com/thoughtbot/factory_bot_rails]
  gem 'factory_bot_rails'

  # Simulates a browser for integration/system tests [https://github.com/teamcapybara/capybara]
  gem 'capybara'

  # Drives a real (headless) browser for system specs that exercise client-side JS,
  # e.g. the theme toggle Stimulus controller [https://github.com/SeleniumHQ/selenium]
  gem 'selenium-webdriver'

  # Code coverage for Ruby [https://github.com/simplecov-ruby/simplecov]
  gem 'simplecov', require: false
end
