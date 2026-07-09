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
    # PR5 (notes-crud) introduces `before_validation` defaulting for a blank
    # name — see "default name" below — which supersedes PR1's original
    # "blank name is invalid" behavior (a blank name is no longer reachable
    # through normal create/update flows, since it is defaulted to "Sin
    # título" before the presence check ever runs). The presence validator
    # itself stays as defense-in-depth, asserted at the validator level
    # instead of through behavior.
    it 'still declares a presence validator on name (defense-in-depth)' do
      expect(described_class.validators_on(:name)).to include(an_instance_of(ActiveRecord::Validations::PresenceValidator))
    end

    it 'is valid with a name and an owning user' do
      folder = described_class.new(user: user, name: 'Personal')

      expect(folder).to be_valid
    end
  end

  describe 'default name (spec: notes-crud "Creating a folder with an empty name falls back")' do
    it 'falls back to "Sin título" when created with a blank name' do
      folder = described_class.create!(user: user, name: '')

      expect(folder.name).to eq('Sin título')
    end

    it 'falls back to "Sin título" when created with no name at all' do
      folder = described_class.create!(user: user, name: nil)

      expect(folder.name).to eq('Sin título')
    end

    it 'keeps an explicitly typed name untouched' do
      folder = described_class.create!(user: user, name: 'Trabajo')

      expect(folder.name).to eq('Trabajo')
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
