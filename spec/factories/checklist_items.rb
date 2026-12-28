# frozen_string_literal: true

FactoryBot.define do
  factory :checklist_item do
    task
    sequence(:text) { |n| "Item #{n}" }
  end
end
