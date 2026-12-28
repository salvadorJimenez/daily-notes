# frozen_string_literal: true

FactoryBot.define do
  factory :label do
    board
    sequence(:name) { |n| "Label #{n}" }
    color { 'blue' }
  end
end
