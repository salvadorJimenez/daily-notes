# frozen_string_literal: true

require 'rails_helper'

# T3/S3 (odd/tasks/notes-sidebar-improvements.md): the sidebar's inline
# CREATE rows ("+ Nueva carpeta" in NOTAS, "+" in TABLEROS) stay open while
# focused and close — discarding the typed text — when focus leaves the
# form (click elsewhere, tab away) or on Escape, but never close while a
# submit is in flight (Enter still creates the record). Real browser driver
# required: focus/blur/focusout and Escape key handling are real DOM/JS
# interactions a `:rack_test` driver cannot exercise.
RSpec.describe 'Sidebar inline create (close on blur/Escape, Enter still creates)', type: :system do
  let(:password) { 'correct-horse-1' }
  let!(:user) { create(:user, :confirmed, password: password, password_confirmation: password) }

  before do
    driven_by(:selenium_chrome_headless)
    login_as(user, password)
  end

  describe 'NOTAS new-folder input' do
    it 'closes and discards the text when focus leaves via tab' do
      visit root_path

      find('.sidebar-section.notas .sidebar-section__add').click
      field = find('.folder--inline-form .inline-form__input')
      expect(field).to be_visible
      field.set('Trabajo')
      field.send_keys(:tab)

      # Hidden again (focus moved outside the form) and no folder created —
      # the draft is discarded, not submitted.
      expect(page).to have_no_selector('.folder--inline-form .inline-form__input')
      expect(Folder.exists?(user_id: user.id, name: 'Trabajo')).to be(false)
    end

    it 'discards the draft so reopening with "+" starts blank again' do
      visit root_path

      find('.sidebar-section.notas .sidebar-section__add').click
      field = find('.folder--inline-form .inline-form__input')
      field.set('Trabajo')
      field.send_keys(:tab)
      expect(page).to have_no_selector('.folder--inline-form .inline-form__input')

      find('.sidebar-section.notas .sidebar-section__add').click
      expect(find('.folder--inline-form .inline-form__input').value).to eq('')
    end

    it 'stays open through the Enter submit and creates the folder' do
      visit root_path

      find('.sidebar-section.notas .sidebar-section__add').click
      field = find('.folder--inline-form .inline-form__input')
      field.set('Trabajo')
      field.send_keys(:enter)

      # The turbo_stream response replaces the form row with a fresh hidden
      # copy — the blur rules must not double-close it or error mid-flight.
      expect(page).to have_selector('.folder__name', text: 'Trabajo')
      expect(page).to have_no_selector('.folder--inline-form .inline-form__input')
      expect(Folder.exists?(user_id: user.id, name: 'Trabajo')).to be(true)
    end

    it 'closes on Escape and discards the text without creating a folder' do
      visit root_path

      find('.sidebar-section.notas .sidebar-section__add').click
      field = find('.folder--inline-form .inline-form__input')
      expect(field).to be_visible
      field.set('Trabajo')
      field.send_keys(:escape)

      expect(page).to have_no_selector('.folder--inline-form .inline-form__input')
      expect(Folder.exists?(user_id: user.id, name: 'Trabajo')).to be(false)
    end
  end

  describe 'TABLEROS new-board input' do
    it 'closes and discards the text when clicking elsewhere' do
      visit root_path

      find('.sidebar-section.tableros .sidebar-section__add').click
      field = find('.board--inline-form .inline-form__input')
      expect(field).to be_visible
      field.set('Sprint 12')
      find('.sidebar-header').click

      expect(page).to have_no_selector('.board--inline-form .inline-form__input')
      expect(Board.exists?(user_id: user.id, name: 'Sprint 12')).to be(false)
    end

    it 'discards the draft so reopening with "+" starts blank again' do
      visit root_path

      find('.sidebar-section.tableros .sidebar-section__add').click
      field = find('.board--inline-form .inline-form__input')
      field.set('Sprint 12')
      find('.sidebar-header').click
      expect(page).to have_no_selector('.board--inline-form .inline-form__input')

      find('.sidebar-section.tableros .sidebar-section__add').click
      expect(find('.board--inline-form .inline-form__input').value).to eq('')
    end

    it 'stays open through the Enter submit and creates the board' do
      visit root_path

      find('.sidebar-section.tableros .sidebar-section__add').click
      field = find('.board--inline-form .inline-form__input')
      field.set('Sprint 12')
      field.send_keys(:enter)

      expect(page).to have_selector('.note__link', text: 'Sprint 12')
      expect(page).to have_no_selector('.board--inline-form .inline-form__input')
      expect(Board.exists?(user_id: user.id, name: 'Sprint 12')).to be(true)
    end
  end
end
