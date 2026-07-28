# frozen_string_literal: true

require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe QueueReassignmentJob do
  let(:agent) { User.create!(name: 'Agent', email: "agent-#{SecureRandom.hex(4)}@test.com") }
  let(:channel) { Channel::WebWidget.create!(website_url: 'https://test.example.com') }
  let(:inbox) { Inbox.create!(name: 'Test Inbox', channel: channel, enable_auto_assignment: true, auto_assignment_config: { 'max_assignment_limit' => 1 }) }
  let(:contact) { Contact.create!(name: 'Contact', email: "c-#{SecureRandom.hex(4)}@test.com") }

  def create_conversation(waiting_since: Time.current)
    contact_inbox = ContactInbox.create!(contact: contact, inbox: inbox, source_id: SecureRandom.hex(4))
    Conversation.create!(inbox: inbox, contact: contact, contact_inbox: contact_inbox).tap do |conv|
      conv.update_columns(waiting_since: waiting_since)
    end
  end

  before do
    InboxMember.create!(user: agent, inbox: inbox)
    allow(OnlineStatusTracker).to receive(:get_available_users).and_return(agent.id.to_s => 'online')
    allow(Redis::LockManager).to receive(:new).and_return(
      instance_double(Redis::LockManager, lock: true, unlock: true)
    )
    # Prevent auto-assignment during conversation creation so they stay unassigned
    allow(AutoAssignment::AgentAssignmentService).to receive(:new).and_return(
      instance_double(AutoAssignment::AgentAssignmentService, perform: nil)
    )
  end

  describe '#perform' do
    context 'when there is a queued conversation' do
      it 'assigns the oldest waiting conversation (waiting_since ASC)' do
        older = create_conversation(waiting_since: 1.hour.ago)
        newer = create_conversation(waiting_since: 5.minutes.ago)

        # Allow real assignment for the job execution
        allow(AutoAssignment::AgentAssignmentService).to receive(:new).and_call_original

        described_class.perform_now(inbox_id: inbox.id)

        expect(older.reload.assignee).to eq(agent)
        # Agent has capacity 1, so newer stays queued
        expect(newer.reload.assignee).to be_nil
      end
    end

    context 'when there are multiple queued conversations and multiple agents available' do
      let(:agent2) { User.create!(name: 'Agent2', email: "agent2-#{SecureRandom.hex(4)}@test.com") }

      it 'assigns as many conversations as agents with capacity (loop)' do
        InboxMember.create!(user: agent2, inbox: inbox)
        allow(OnlineStatusTracker).to receive(:get_available_users)
          .and_return(agent.id.to_s => 'online', agent2.id.to_s => 'online')

        conv1 = create_conversation(waiting_since: 2.hours.ago)
        conv2 = create_conversation(waiting_since: 1.hour.ago)
        conv3 = create_conversation(waiting_since: 5.minutes.ago)

        allow(AutoAssignment::AgentAssignmentService).to receive(:new).and_call_original

        described_class.perform_now(inbox_id: inbox.id)

        expect(conv1.reload.assignee).not_to be_nil
        expect(conv2.reload.assignee).not_to be_nil
        expect(conv3.reload.assignee).to be_nil
      end
    end

    context 'when there are no queued conversations' do
      it 'is a no-op' do
        expect_any_instance_of(AutoAssignment::AgentAssignmentService).not_to receive(:perform)

        described_class.perform_now(inbox_id: inbox.id)
      end
    end

    context 'when the inbox does not exist' do
      it 'is a no-op' do
        expect { described_class.perform_now(inbox_id: 'nonexistent') }.not_to raise_error
      end
    end
  end
end
