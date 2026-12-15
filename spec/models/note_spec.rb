# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Note, type: :model do
  let(:user) do
    User.create!(
      email: 'note-owner@example.com',
      password: 'super-secret-1',
      password_confirmation: 'super-secret-1'
    )
  end
  let(:folder) { Folder.create!(user: user, name: 'Personal') }

  describe 'associations' do
    it 'belongs to a folder' do
      expect(described_class.reflect_on_association(:folder).macro).to eq(:belongs_to)
    end

    it 'belongs to a user' do
      expect(described_class.reflect_on_association(:user).macro).to eq(:belongs_to)
    end

    it 'has many blocks' do
      expect(described_class.reflect_on_association(:blocks).macro).to eq(:has_many)
    end
  end

  describe 'validations' do
    # PR5 (notes-crud) introduces `before_validation` defaulting for a blank
    # title — see "default title" below — which supersedes PR1's original
    # "blank title is invalid" behavior (a blank title is no longer
    # reachable through normal create/update flows). The presence validator
    # itself stays as defense-in-depth, asserted at the validator level.
    it 'still declares a presence validator on title (defense-in-depth)' do
      expect(described_class.validators_on(:title)).to include(an_instance_of(ActiveRecord::Validations::PresenceValidator))
    end

    it 'is valid with a title and an owning folder' do
      note = described_class.new(folder: folder, title: 'Grocery list')

      expect(note).to be_valid
    end
  end

  describe 'body document validation (continuous-editor T1/S7)' do
    # The document shape rules themselves live in Notes::Document (see
    # spec/models/notes/document_spec.rb) — this only proves the Note model
    # wired the validator in: an invalid document body makes the whole
    # Note invalid (errors on :body), so the controller answers 422 and
    # nothing invalid ever reaches the database.
    it 'is invalid when body is not a valid doc document' do
      note = described_class.new(folder: folder, title: 'Plan', body: { 'type' => 'blockquote', 'content' => [] })

      expect(note).not_to be_valid
      expect(note.errors[:body]).to be_present
    end

    it 'is valid with a real document body' do
      body = { 'type' => 'doc', 'content' => [{ 'type' => 'paragraph', 'content' => [] }] }
      note = described_class.new(folder: folder, title: 'Plan', body: body)

      expect(note).to be_valid
    end

    it 'defaults body to the empty doc document' do
      note = described_class.create!(folder: folder, title: 'Plan')

      expect(note.body).to eq({ 'type' => 'doc', 'content' => [] })
    end
  end

  describe 'body validation only when the body changes (continuous-editor T2a)' do
    # The document rules themselves live in Notes::Document; these pin the
    # conditional on Note's validation: a title-only autosave (the common
    # case) must not pay for a document walk/serialization at all, while a
    # body change must still be validated (exactly once).
    it 'skips body validation when the body does not change (title-only save)' do
      note = described_class.create!(folder: folder, title: 'Plan')
      allow(Notes::Document).to receive(:new).and_call_original

      note.update!(title: 'Nuevo plan')

      expect(Notes::Document).not_to have_received(:new)
    end

    it 'validates the body when the body changes' do
      note = described_class.create!(folder: folder, title: 'Plan')
      allow(Notes::Document).to receive(:new).and_call_original

      note.update!(body: { 'type' => 'doc', 'content' => [{ 'type' => 'paragraph', 'content' => [] }] })

      expect(Notes::Document).to have_received(:new).once
    end
  end

  describe 'default title (spec: notes-crud "Inline note creation inside a folder")' do
    it 'falls back to "Sin título" when created with a blank title' do
      note = described_class.create!(folder: folder, title: '')

      expect(note.title).to eq('Sin título')
    end

    it 'falls back to "Sin título" when created with no title at all' do
      note = described_class.create!(folder: folder, title: nil)

      expect(note.title).to eq('Sin título')
    end

    it 'keeps an explicitly typed title untouched' do
      note = described_class.create!(folder: folder, title: 'Plan Q3')

      expect(note.title).to eq('Plan Q3')
    end
  end

  describe 'font_family enum' do
    it 'defaults to sans when not explicitly set' do
      note = described_class.create!(folder: folder, title: 'Untitled')

      expect(note.font_family).to eq('sans')
    end

    it 'accepts serif and mono values' do
      note = described_class.create!(folder: folder, title: 'Serif note', font_family: :serif)

      expect(note.font_family).to eq('serif')
    end

    it 'rejects a font_family value outside the allowed enum' do
      note = described_class.new(folder: folder, title: 'Bad font')

      expect { note.font_family = 'italic' }.to raise_error(ArgumentError)
    end
  end

  describe 'denormalized user_id' do
    it 'backfills user from its folder when not explicitly set' do
      note = described_class.create!(folder: folder, title: 'Inherits owner')

      expect(note.user).to eq(user)
    end
  end

  # continuous-editor T7a (S5): title AND document-text matching used by
  # SearchesController (GET /search). See the scope's own comments in
  # app/models/note.rb for the JSON-path semantics these specs pin down;
  # the legacy block-content examples below still hold until the block
  # discard step (T7e/S8) runs.
  describe '.matching' do
    def matches(term)
      user.notes.matching(term).to_a
    end

    it 'matches by title, case-insensitively' do
      note = described_class.create!(folder: folder, title: 'Reporte trimestral')

      expect(matches('trimestral')).to include(note)
      expect(matches('TRIMESTRAL')).to include(note)
    end

    it 'matches paragraph and heading string values, not just the title' do
      note = described_class.create!(folder: folder, title: 'Bitácora')
      note.blocks.create!(block_type: :paragraph, content: { 'text' => 'El plan secreto del proyecto' })
      note.blocks.create!(block_type: :heading, content: { 'text' => 'Agenda de la reunión' })

      expect(matches('secreto')).to include(note)
      expect(matches('REUNIÓN')).to include(note)
    end

    # continuous-editor T7a (S5): the note's ONE continuous document
    # (notes.body) is searchable by the TEXT its text nodes carry — never by
    # node type names ("paragraph", "callout"), attribute values ("info",
    # "bold") or structure keys.
    describe 'matching the continuous document body' do
      def note_with_body(content)
        described_class.create!(folder: folder, title: 'Documento', body: { 'type' => 'doc', 'content' => content })
      end

      def paragraph_with_text
        lambda do |value|
          { 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => value }] }
        end
      end

      it 'matches the text carried by the document text nodes' do
        note = note_with_body(
          [{ 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'El plan secreto del proyecto' }] }]
        )

        expect(matches('secreto')).to include(note)
        expect(matches('SECRETO')).to include(note)
      end

      it 'matches text inside a callout, a table cell and a code block' do
        note = note_with_body(
          [
            { 'type' => 'callout', 'attrs' => { 'variant' => 'info', 'emoji' => nil },
              'content' => [paragraph_with_text.call('cuidado con el foso')] },
            { 'type' => 'table',
              'content' => [
                { 'type' => 'tableRow',
                  'content' => [
                    { 'type' => 'tableHeader', 'attrs' => { 'colspan' => 1, 'rowspan' => 1, 'colwidth' => nil },
                      'content' => [paragraph_with_text.call('Objetivo')] }
                  ] }
              ] },
            { 'type' => 'codeBlock', 'attrs' => { 'language' => nil },
              'content' => [{ 'type' => 'text', 'text' => 'puts :secreto_en_el_codigo' }] }
          ]
        )

        expect(matches('foso')).to include(note)
        expect(matches('objetivo')).to include(note)
        expect(matches('secreto_en_el_codigo')).to include(note)
      end

      # RED observed before the fix: `.matching` walked EVERY string value of
      # the body JSON, so the stored node type names ("paragraph",
      # "callout"), the callout variant ("info") and the mark types ("bold")
      # all matched, and a document with only a callout was found by
      # searching "paragraph".
      it 'never matches node type names, attribute values or mark types' do
        note_with_body(
          [
            { 'type' => 'callout', 'attrs' => { 'variant' => 'info', 'emoji' => nil },
              'content' => [{ 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'solo texto' }] }] },
            { 'type' => 'paragraph',
              'content' => [{ 'type' => 'text', 'marks' => [{ 'type' => 'bold' }], 'text' => 'negrita' }] }
          ]
        )

        # "text" itself cannot be listed here: it is a substring of the
        # sample text ("texto"), so any search would hit it.
        %w[paragraph callout info bold heading].each do |structure_word|
          message = "searching \"#{structure_word}\" matched a node name, attribute value or mark type"
          expect(matches(structure_word)).to be_empty, message
        end
        expect(matches('solo texto')).to be_present
      end
    end

    it 'matches checklist item texts' do
      note = described_class.create!(folder: folder, title: 'Pendientes')
      note.blocks.create!(
        block_type: :checklist,
        content: { 'items' => [{ 'text' => 'Comprar pan integral', 'checked' => true }] }
      )

      expect(matches('pan integral')).to include(note)
    end

    it 'matches bulleted list item texts' do
      note = described_class.create!(folder: folder, title: 'Lista suelta')
      note.blocks.create!(block_type: :bulleted_list, content: { 'items' => ['Comprar leche'] })

      expect(matches('leche')).to include(note)
    end

    it 'matches table column and cell texts' do
      note = described_class.create!(folder: folder, title: 'Cuadro')
      note.blocks.create!(
        block_type: :table,
        content: { 'columns' => %w[Tarea Estado], 'rows' => [['Hacer cafe', 'pendiente']] }
      )

      expect(matches('hacer cafe')).to include(note)
      expect(matches('estado')).to include(note)
    end

    it 'does not match JSON keys or structure (e.g. "text", "items", "rows", "columns")' do
      note = described_class.create!(folder: folder, title: 'X')
      note.blocks.create!(block_type: :paragraph, content: { 'text' => 'Hola mundo' })
      note.blocks.create!(block_type: :bulleted_list, content: { 'items' => ['algo'] })
      note.blocks.create!(block_type: :table, content: { 'columns' => %w[A B], 'rows' => [['', '']] })

      %w[text items rows columns].each do |key|
        expect(matches(key)).to be_empty, "searching \"#{key}\" matched by JSON key"
      end
    end

    it 'ignores checklist completion flags (booleans are not string values)' do
      note = described_class.create!(folder: folder, title: 'X')
      note.blocks.create!(
        block_type: :checklist,
        content: { 'items' => [{ 'text' => 'Solo texto', 'checked' => true }] }
      )

      expect(matches('true')).to be_empty
      expect(matches('false')).to be_empty
    end

    it 'treats user-typed wildcards (% _ \\) literally' do
      percent = described_class.create!(folder: folder, title: '100% definitivo')
      described_class.create!(folder: folder, title: '100x definitivo')

      underscore = described_class.create!(folder: folder, title: 'X')
      underscore.blocks.create!(block_type: :paragraph, content: { 'text' => 'a_b literal' })
      underscore.blocks.create!(block_type: :paragraph, content: { 'text' => 'axb' })

      backslash = described_class.create!(folder: folder, title: 'X')
      backslash.blocks.create!(block_type: :paragraph, content: { 'text' => 'ruta\\nueva' })

      expect(matches('100%')).to eq([percent])
      expect(matches('a_b')).to include(underscore)
      expect(matches('a_b')).not_to include(*user.notes.where.not(id: underscore.id))
      expect(matches('ta\\nue')).to eq([backslash])
    end

    it 'orders by title case-insensitively, then by id' do
      beta = described_class.create!(folder: folder, title: 'Nota Beta')
      alfa = described_class.create!(folder: folder, title: 'nota alfa')
      primero = described_class.create!(folder: folder, title: 'Doble')
      segundo = described_class.create!(folder: folder, title: 'Doble')

      expect(matches('nota')).to eq([alfa, beta])
      expect(matches('doble')).to eq([primero, segundo])
    end

    it 'is scoped by the relation it is chained on (caller scopes to current_user)' do
      other = User.create!(
        email: 'other-search-owner@example.com',
        password: 'super-secret-1',
        password_confirmation: 'super-secret-1'
      )
      other_folder = Folder.create!(user: other, name: 'Ajena')
      secret = described_class.create!(folder: other_folder, title: 'Nota confidencial ajena')

      expect(matches('confidencial')).to be_empty
      expect(other.notes.matching('confidencial')).to eq([secret])
    end
  end

  describe 'cascade destroy' do
    it 'destroys its blocks when the note is destroyed' do
      note = described_class.create!(folder: folder, title: 'With blocks')
      note.blocks.create!(block_type: :paragraph, content: { 'text' => 'one' })
      note.blocks.create!(block_type: :paragraph, content: { 'text' => 'two' })
      note.blocks.create!(block_type: :paragraph, content: { 'text' => 'three' })

      expect { note.destroy }.to change(Block, :count).by(-3)
    end
  end
end
