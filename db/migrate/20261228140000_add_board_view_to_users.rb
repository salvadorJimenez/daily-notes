# frozen_string_literal: true

# boards-redesign B7 (S7): the board view each user chose, cards or grouped
# list. Defaults to the cards view, so existing users see no change.
class AddBoardViewToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :board_view, :string, null: false, default: 'cards'
  end
end
