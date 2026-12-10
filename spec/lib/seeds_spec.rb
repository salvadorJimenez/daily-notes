# frozen_string_literal: true

require 'rails_helper'

# Portfolio readiness (odd/tasks/portfolio-readiness.md, S4): a fresh clone
# gets a development sample account WITH sample content, so the app is not an
# empty shell. Seeds must be development-only (the password is public), idempotent,
# and must never add content to an account that already has data.
RSpec.describe 'db/seeds.rb' do
  def run_seeds_in(environment)
    allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new(environment))
    load Rails.root.join('db/seeds.rb').to_s
  end

  let(:dev_user) { User.find_by(email: 'dev@example.test') }

  context 'in development' do
    it 'creates the confirmed sample account' do
      run_seeds_in('development')

      expect(dev_user).to be_confirmed
      expect(dev_user.valid_password?('Test1234')).to be(true)
    end

    it 'fills an empty account with folders, notes covering every block type, and a populated board' do
      run_seeds_in('development')

      expect(dev_user.folders.count).to be >= 2
      expect(dev_user.notes.count).to be >= 3
      expect(dev_user.blocks.distinct.pluck(:block_type))
        .to match_array(%w[paragraph heading checklist bulleted_list table])
      expect(dev_user.boards.count).to be >= 1
      expect(dev_user.tasks.count).to be >= 4
      expect(dev_user.boards.first.columns.map { |column| column.tasks.count }).to all(be >= 1)
    end

    it 'is idempotent: running it again changes nothing' do
      run_seeds_in('development')

      expect { run_seeds_in('development') }
        .not_to(change { [User.count, Folder.count, Note.count, Block.count, Board.count, Column.count, Task.count] })
    end

    it 'never adds sample content to an account that already has data' do
      existing = create(:user, :confirmed, email: 'dev@example.test')
      create(:folder, user: existing, name: 'Mis cosas')

      expect { run_seeds_in('development') }.not_to(change { [Folder.count, Note.count, Board.count] })
    end
  end

  %w[test production].each do |environment|
    it "creates nothing in #{environment}" do
      expect { run_seeds_in(environment) }.not_to(change { [User.count, Folder.count, Board.count] })
    end
  end
end
