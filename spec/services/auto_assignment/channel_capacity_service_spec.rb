# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AutoAssignment::ChannelCapacityService do
  let(:agent_a) { User.create!(name: 'Agent A', email: "agent-a-#{SecureRandom.hex(4)}@test.com") }
  let(:agent_b) { User.create!(name: 'Agent B', email: "agent-b-#{SecureRandom.hex(4)}@test.com") }
  let(:channel) { Channel::WebWidget.create!(website_url: 'https://test.example.com') }
  let(:inbox) { Inbox.create!(name: 'Test Inbox', channel: channel, auto_assignment_config: auto_assignment_config) }
  let(:auto_assignment_config) { {} }
  let(:contact) { Contact.create!(name: 'Contact', email: "c-#{SecureRandom.hex(4)}@test.com") }

  before do
    InboxMember.create!(user: agent_a, inbox: inbox)
    InboxMember.create!(user: agent_b, inbox: inbox)
  end

  def open_conversation_for(agent, target_inbox = inbox)
    contact_inbox = ContactInbox.create!(contact: contact, inbox: target_inbox, source_id: SecureRandom.hex(4))
    Conversation.create!(inbox: target_inbox, contact: contact, contact_inbox: contact_inbox, assignee: agent)
  end

  describe '#eligible_agent_ids' do
    context 'when no capacity limit is configured' do
      it 'returns all agents in the assignment scope' do
        expect(described_class.new(inbox: inbox).eligible_agent_ids).to contain_exactly(agent_a.id, agent_b.id)
      end
    end

    context 'when a channel max_assignment_limit is configured' do
      let(:auto_assignment_config) { { 'max_assignment_limit' => 1 } }

      it 'excludes agents that reached the limit on open conversations' do
        open_conversation_for(agent_a)

        expect(described_class.new(inbox: inbox).eligible_agent_ids).to contain_exactly(agent_b.id)
      end

      it 'counts open conversations across ALL inboxes the agent belongs to (cross-inbox capacity)' do
        other_channel = Channel::WebWidget.create!(website_url: 'https://other.example.com')
        other_inbox = Inbox.create!(name: 'Other Inbox', channel: other_channel)
        InboxMember.create!(user: agent_a, inbox: other_inbox)
        open_conversation_for(agent_a, other_inbox)

        expect(described_class.new(inbox: inbox).eligible_agent_ids).to contain_exactly(agent_b.id)
      end
    end

    context 'when assignment_scope is teams' do
      let(:team) { Team.create!(name: "Team #{SecureRandom.hex(4)}") }
      let(:auto_assignment_config) { { 'assignment_scope' => 'teams', 'team_ids' => [team.id] } }

      before { team.add_members([agent_a.id]) }

      it 'restricts candidates to team members regardless of inbox membership' do
        expect(described_class.new(inbox: inbox).eligible_agent_ids).to contain_exactly(agent_a.id)
      end
    end

    context 'when assignment_scope is teams with a team limit and capacity_precedence=team' do
      let(:team) { Team.create!(name: "Team #{SecureRandom.hex(4)}", max_assignment_limit: 1, limit_enabled: true) }
      let(:auto_assignment_config) do
        { 'assignment_scope' => 'teams', 'team_ids' => [team.id], 'capacity_precedence' => 'team',
          'max_assignment_limit' => 5 }
      end

      before { team.add_members([agent_a.id, agent_b.id]) }

      it 'applies the team limit instead of the channel limit' do
        open_conversation_for(agent_a)

        expect(described_class.new(inbox: inbox).eligible_agent_ids).to contain_exactly(agent_b.id)
      end
    end
  end
end
