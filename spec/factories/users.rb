# frozen_string_literal: true

FactoryBot.define do
  factory :user do
    sequence(:email) { |n| "user#{n}@example.com" }
    password { 'super-secret-1' }
    password_confirmation { 'super-secret-1' }

    trait :confirmed do
      after(:create, &:confirm)
    end
  end
end
