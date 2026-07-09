# frozen_string_literal: true

FactoryBot.define do
  factory :note do
    folder
    sequence(:title) { |n| "Note #{n}" }
  end
end
