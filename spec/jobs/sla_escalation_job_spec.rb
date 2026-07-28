# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SlaEscalationJob do
  let(:channel) { Channel::WebWidget.create!(website_url: 'https://test.example.com') }
  let(:inbox) do
    Inbox.create!(
      name: 'SLA Inbox',
      channel: channel,
      enable_auto_assignment: true,
      auto_assignment_config: { 'sla_minutes' => 10 }
    )
  end
  let(:contact) { Contact.create!(name: 'Contact', email: "c-#{SecureRandom.hex(4)}@test.com") }

  before do
    # Prevent auto-assignment so conversations stay unassigned for SLA tests
    allow(AutoAssignment::AgentAssignmentService).to receive(:new).and_return(
      instance_double(AutoAssignment::AgentAssignmentService, perform: nil)
    )
  end

  def create_queued_conversation(waiting_since:, priority: :medium)
    contact_inbox = ContactInbox.create!(contact: contact, inbox: inbox, source_id: SecureRandom.hex(4))
    Conversation.create!(
      inbox: inbox,
      contact: contact,
      contact_inbox: contact_inbox,
      priority: priority
    ).tap do |conv|
      conv.update_columns(waiting_since: waiting_since)
    end
  end

  describe '#perform' do
    it 'escalates overdue queued conversations to urgent' do
      old_conv = create_queued_conversation(waiting_since: 20.minutes.ago)

      described_class.new.perform

      expect(old_conv.reload.priority).to eq('urgent')
    end

    it 'does not escalate conversations within the SLA threshold' do
      recent_conv = create_queued_conversation(waiting_since: 3.minutes.ago)

      described_class.new.perform

      expect(recent_conv.reload.priority).to eq('medium')
    end

    it 'does not escalate conversations already urgent' do
      urgent_conv = create_queued_conversation(waiting_since: 20.minutes.ago, priority: :urgent)

      described_class.new.perform

      expect(urgent_conv.reload.priority).to eq('urgent')
    end

    it 'does not escalate conversations that are assigned' do
      agent = User.create!(name: 'Agent', email: "agent-#{SecureRandom.hex(4)}@test.com")
      old_conv = create_queued_conversation(waiting_since: 20.minutes.ago)
      old_conv.update!(assignee: agent)

      described_class.new.perform

      expect(old_conv.reload.priority).to eq('medium')
    end

    it 'skips inboxes without auto assignment enabled' do
      inbox.update!(enable_auto_assignment: false)
      old_conv = create_queued_conversation(waiting_since: 20.minutes.ago)

      described_class.new.perform

      expect(old_conv.reload.priority).to eq('medium')
    end

    it 'uses default SLA minutes when not configured per inbox' do
      inbox.update!(auto_assignment_config: {})
      old_conv = create_queued_conversation(waiting_since: 20.minutes.ago)

      allow_any_instance_of(SlaEscalationJob).to receive(:default_sla_minutes).and_return(10)
      described_class.new.perform

      expect(old_conv.reload.priority).to eq('urgent')
    end
  end
end
