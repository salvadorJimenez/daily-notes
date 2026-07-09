# frozen_string_literal: true

FactoryBot.define do
  factory :board do
    user
    sequence(:name) { |n| "Board #{n}" }
  end
end
