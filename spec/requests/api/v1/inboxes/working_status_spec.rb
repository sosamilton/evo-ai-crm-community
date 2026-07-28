# frozen_string_literal: true

require 'rails_helper'
require 'webmock/rspec'

RSpec.describe 'Api::V1::Inboxes::WorkingStatus', type: :request do
  let(:base_url) { 'http://auth.test' }
  let(:validate_url) { "#{base_url}/api/v1/auth/validate" }
  let(:token) { 'test-bearer-token' }
  let(:headers) { { 'Authorization' => "Bearer #{token}" } }

  let!(:user) { User.create!(name: 'Admin', email: "admin-#{SecureRandom.hex(4)}@example.com") }
  let!(:channel) { Channel::WebWidget.create!(website_url: 'https://test.example.com') }
  let!(:inbox) { Inbox.create!(name: 'Test Inbox', channel: channel) }

  around do |example|
    original_base_url = ENV['EVO_AUTH_SERVICE_URL']
    ENV['EVO_AUTH_SERVICE_URL'] = base_url
    Rails.cache.clear
    Current.reset
    example.run
    Rails.cache.clear
    Current.reset
    ENV['EVO_AUTH_SERVICE_URL'] = original_base_url
  end

  def stub_auth(role_key:, granted: [])
    stub_request(:post, validate_url)
      .with(headers: { 'Authorization' => "Bearer #{token}" })
      .to_return(
        status: 200,
        body: {
          success: true,
          data: { user: { id: user.id, email: user.email, role: { id: 1, key: role_key, name: role_key } } }
        }.to_json,
        headers: { 'Content-Type': 'application/json' }
      )

    stub_request(:post, "#{base_url}/api/v1/users/#{user.id}/check_permission")
      .to_return do |request|
        permission_key = JSON.parse(request.body)['permission_key']
        {
          status: 200,
          body: { success: true, data: { has_permission: granted.include?(permission_key) } }.to_json,
          headers: { 'Content-Type': 'application/json' }
        }
      end
  end

  def json_response
    JSON.parse(response.body)
  end

  describe 'GET /api/v1/inboxes/:inbox_id/working_status' do
    context 'when authenticated with inboxes.read permission' do
      before do
        InboxMember.create!(inbox: inbox, user: user)
        stub_auth(role_key: 'agent', granted: %w[inboxes.read])
      end

      it 'returns working status data' do
        get "/api/v1/inboxes/#{inbox.id}/working_status", headers: headers, as: :json

        expect(response).to have_http_status(:ok)
        data = json_response['data']
        expect(data).to include('working_now', 'closes_within_buffer', 'queue_size')
        expect(data['queue_size']).to eq(0)
      end

      it 'returns queue_size counting open unassigned conversations' do
        contact = Contact.create!(name: 'Contact', email: "c-#{SecureRandom.hex(4)}@test.com")
        contact_inbox = ContactInbox.create!(contact: contact, inbox: inbox, source_id: SecureRandom.hex(4))
        Conversation.create!(inbox: inbox, contact: contact, contact_inbox: contact_inbox, status: :open, assignee_id: nil)

        get "/api/v1/inboxes/#{inbox.id}/working_status", headers: headers, as: :json

        expect(json_response['data']['queue_size']).to eq(1)
      end

      it 'accepts buffer_minutes param' do
        get "/api/v1/inboxes/#{inbox.id}/working_status?buffer_minutes=10", headers: headers, as: :json

        expect(response).to have_http_status(:ok)
        expect(json_response['data']).to have_key('closes_within_buffer')
      end

      context 'when working hours are enabled and close within buffer' do
        before do
          inbox.update!(working_hours_enabled: true, timezone: 'UTC')
          now = Time.zone.now.in_time_zone('UTC')
          # Set today's working hours: open 00:00, close in 5 minutes
          wh = inbox.working_hours.find_by(day_of_week: now.to_date.wday)
          wh.update!(closed_all_day: false, open_all_day: false,
                     open_hour: 0, open_minutes: 0,
                     close_hour: now.hour, close_minutes: now.min + 5)
        end

        it 'returns closes_within_buffer=true when buffer >= minutes until close' do
          get "/api/v1/inboxes/#{inbox.id}/working_status?buffer_minutes=10", headers: headers, as: :json

          expect(json_response['data']['closes_within_buffer']).to be true
        end

        it 'returns closes_within_buffer=false when buffer < minutes until close' do
          get "/api/v1/inboxes/#{inbox.id}/working_status?buffer_minutes=1", headers: headers, as: :json

          expect(json_response['data']['closes_within_buffer']).to be false
        end
      end
    end

    context 'when user lacks inboxes.read permission' do
      before do
        stub_auth(role_key: 'agent_restricted', granted: [])
      end

      it 'denies access' do
        get "/api/v1/inboxes/#{inbox.id}/working_status", headers: headers, as: :json

        expect(response).not_to have_http_status(:ok)
      end
    end
  end
end
