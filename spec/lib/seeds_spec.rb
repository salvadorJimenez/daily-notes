# frozen_string_literal: true

require 'rails_helper'

# Portfolio readiness (odd/tasks/portfolio-readiness.md, S4): a fresh clone
# gets a development sample account WITH sample content, so the app is not an
# empty shell. Seeds must be development-only (the password is public), idempotent,
# and must never add content to an account that already has data.
#
# continuous-editor T7c: sample note content is ONE notes.body Tiptap
# document per note — covering paragraph, heading, bullet list, checklist,
# table, callout and code block — valid under Notes::Document (the notes
# would not even save otherwise, but these examples pin it down). The old
# per-note Block rows are no longer created; the boards are untouched.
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

    it 'fills an empty account with folders, notes whose documents cover every node type, and a populated board' do
      run_seeds_in('development')

      expect(dev_user.folders.count).to be >= 2
      expect(dev_user.notes.count).to be >= 3
      expect(dev_user.boards.count).to be >= 1
      expect(dev_user.tasks.count).to be >= 4
      expect(dev_user.boards.first.columns.map { |column| column.tasks.count }).to all(be >= 1)

      node_types = dev_user.notes.flat_map { |note| note.body['content'] || [] }.pluck('type').uniq
      expect(node_types)
        .to include('heading', 'paragraph', 'taskList', 'bulletList', 'table', 'callout', 'codeBlock')
    end

    it 'is idempotent: running it again changes no rows and leaves the account untouched' do
      run_seeds_in('development')
      account_before = dev_user.reload.attributes.slice('encrypted_password', 'updated_at')

      expect { run_seeds_in('development') }
        .not_to(change { [User.count, Folder.count, Note.count, Board.count, Column.count, Task.count] })
      expect(dev_user.reload.attributes.slice('encrypted_password', 'updated_at')).to eq(account_before)
    end

    it 'never rewrites the password of an account that already exists' do
      create(:user, :confirmed, email: 'dev@example.test',
                                password: 'My-Own-Pass9',
                                password_confirmation: 'My-Own-Pass9')

      run_seeds_in('development')

      expect(dev_user.valid_password?('My-Own-Pass9')).to be(true)
      expect(dev_user.valid_password?('Test1234')).to be(false)
    end

    it 'is all-or-nothing: a failure while seeding leaves no partial sample content and the next run completes it' do
      failures_left = 1
      allow_any_instance_of(Task).to receive(:save!).and_wrap_original do |original, *args, **kwargs, &block|
        if failures_left.positive?
          failures_left -= 1
          raise ActiveRecord::RecordInvalid
        end
        original.call(*args, **kwargs, &block)
      end

      expect { run_seeds_in('development') }.to raise_error(ActiveRecord::RecordInvalid)
      expect([Folder.count, Note.count, Board.count]).to eq([0, 0, 0])

      run_seeds_in('development')
      expect([dev_user.folders.count, dev_user.boards.count]).to eq([2, 1])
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
