# frozen_string_literal: true

require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe QueueReassignmentListener do
  let(:channel) { Channel::WebWidget.create!(website_url: 'https://test.example.com') }
  let(:inbox) { Inbox.create!(name: 'Test Inbox', channel: channel) }
  let(:contact) { Contact.create!(name: 'Contact', email: "c-#{SecureRandom.hex(4)}@test.com") }
  let(:contact_inbox) { ContactInbox.create!(contact: contact, inbox: inbox, source_id: SecureRandom.hex(4)) }
  let(:conversation) { Conversation.create!(inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
  let(:event) { double('Event', data: { conversation: conversation }) }
  let(:listener) { described_class.instance }

  before do
    Sidekiq::Testing.fake!
    QueueReassignmentJob.clear
  end

  describe '#conversation_resolved' do
    it 'enqueues QueueReassignmentJob for the conversation inbox' do
      listener.conversation_resolved(event)

      expect(QueueReassignmentJob.jobs.size).to eq(1)
      expect(QueueReassignmentJob.jobs.first['args'].first['arguments']).to include('inbox_id' => inbox.id)
    end

    context 'when conversation is nil' do
      let(:event) { double('Event', data: { conversation: nil }) }

      it 'does not enqueue any job' do
        listener.conversation_resolved(event)

        expect(QueueReassignmentJob.jobs.size).to eq(0)
      end
    end
  end
end
