# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Folder, type: :model do
  let(:user) do
    User.create!(
      email: 'folder-owner@example.com',
      password: 'super-secret-1',
      password_confirmation: 'super-secret-1'
    )
  end

  describe 'associations' do
    it 'belongs to a user' do
      expect(described_class.reflect_on_association(:user).macro).to eq(:belongs_to)
    end

    it 'has many notes' do
      expect(described_class.reflect_on_association(:notes).macro).to eq(:has_many)
    end
  end

  describe 'validations' do
    it 'is invalid without a name' do
      folder = described_class.new(user: user, name: '')

      expect(folder).not_to be_valid
      expect(folder.errors[:name]).to include("can't be blank")
    end

    it 'is valid with a name and an owning user' do
      folder = described_class.new(user: user, name: 'Personal')

      expect(folder).to be_valid
    end
  end

  describe 'cascade destroy' do
    it 'destroys its notes when the folder is destroyed' do
      folder = described_class.create!(user: user, name: 'Work')
      folder.notes.create!(title: 'Standup notes')
      folder.notes.create!(title: 'Retro notes')

      expect { folder.destroy }.to change(Note, :count).by(-2)
    end
  end
end
