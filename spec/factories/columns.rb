# frozen_string_literal: true

FactoryBot.define do
  factory :column do
    board
    sequence(:name) { |n| "Column #{n}" }
  end
end
