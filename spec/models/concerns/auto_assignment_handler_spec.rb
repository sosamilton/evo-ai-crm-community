# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AutoAssignmentHandler do
  let(:agent) { User.create!(name: 'Agent', email: "agent-#{SecureRandom.hex(4)}@test.com") }
  let(:channel) { Channel::WebWidget.create!(website_url: 'https://test.example.com') }
  let(:inbox) { Inbox.create!(name: 'Test Inbox', channel: channel, enable_auto_assignment: true) }
  let(:contact) { Contact.create!(name: 'Contact', email: "c-#{SecureRandom.hex(4)}@test.com") }

  def new_conversation
    contact_inbox = ContactInbox.create!(contact: contact, inbox: inbox, source_id: SecureRandom.hex(4))
    Conversation.create!(inbox: inbox, contact: contact, contact_inbox: contact_inbox)
  end

  before { InboxMember.create!(user: agent, inbox: inbox) }

  describe '#run_auto_assignment' do
    context 'when no agent is available for assignment' do
      before { allow(OnlineStatusTracker).to receive(:get_available_users).and_return({}) }

      it 'queues the conversation with the _system_queued label (contrato v3 §4.1)' do
        conversation = new_conversation

        expect(conversation.reload.label_list).to include(AutoAssignmentHandler::QUEUED_LABEL)
        expect(conversation.assignee).to be_nil
      end
    end

    context 'when the inbox already has an open unassigned conversation (active queue)' do
      before { allow(OnlineStatusTracker).to receive(:get_available_users).and_return(agent.id.to_s => 'online') }

      it 'queues the new conversation directly, without competing for freed capacity (contrato v3 §4.4)' do
        first_conversation = new_conversation
        expect(first_conversation.reload.assignee).to eq(agent)

        allow(OnlineStatusTracker).to receive(:get_available_users).and_return({})
        second_conversation = new_conversation

        expect(second_conversation.reload.label_list).to include(AutoAssignmentHandler::QUEUED_LABEL)
        expect(second_conversation.assignee).to be_nil
      end
    end

    context 'when an agent successfully receives the conversation' do
      before { allow(OnlineStatusTracker).to receive(:get_available_users).and_return(agent.id.to_s => 'online') }

      it 'does not add the queued label' do
        conversation = new_conversation

        expect(conversation.reload.label_list).not_to include(AutoAssignmentHandler::QUEUED_LABEL)
        expect(conversation.assignee).to eq(agent)
      end
    end
  end

  describe 'clearing the queued label on assignment' do
    before { allow(OnlineStatusTracker).to receive(:get_available_users).and_return({}) }

    it 'removes _system_queued once the conversation gets an assignee' do
      conversation = new_conversation
      expect(conversation.reload.label_list).to include(AutoAssignmentHandler::QUEUED_LABEL)

      conversation.update!(assignee: agent)

      expect(conversation.reload.label_list).not_to include(AutoAssignmentHandler::QUEUED_LABEL)
    end
  end
end
