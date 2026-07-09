# frozen_string_literal: true

FactoryBot.define do
  factory :task do
    column
    sequence(:name) { |n| "Task #{n}" }
  end
end
