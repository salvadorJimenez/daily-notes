# frozen_string_literal: true

FactoryBot.define do
  factory :block do
    note
    block_type { :paragraph }
    content { { 'text' => 'Some paragraph text.' } }

    trait :paragraph do
      block_type { :paragraph }
      content { { 'text' => 'Some paragraph text.' } }
    end

    trait :heading do
      block_type { :heading }
      content { { 'text' => 'A heading' } }
    end

    trait :checklist do
      block_type { :checklist }
      content do
        { 'items' => [{ 'text' => 'First item', 'checked' => false },
                      { 'text' => 'Second item', 'checked' => true }] }
      end
    end

    trait :bulleted_list do
      block_type { :bulleted_list }
      content { { 'items' => ['First item', 'Second item'] } }
    end

    trait :table do
      block_type { :table }
      content { { 'columns' => %w[A B], 'rows' => [%w[a1 b1], %w[a2 b2]] } }
    end
  end
end
