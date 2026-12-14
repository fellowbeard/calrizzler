require 'rails_helper'

RSpec.describe 'Authentication rate limits', type: :request do
  let(:ip_address) { '203.0.113.10' }
  let(:headers) { { 'REMOTE_ADDR' => ip_address } }

  around do |example|
    original_enabled = Rack::Attack.enabled
    original_cache = Rack::Attack.cache.store

    begin
      Rack::Attack.enabled = true
      Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new

      example.run
    ensure
      Rack::Attack.enabled = original_enabled
      Rack::Attack.cache.store = original_cache
    end
  end

  def expect_throttled_response
    expect(response).to have_http_status(:too_many_requests)
    expect(json['error']).to eq('too_many_requests')
    expect(response.headers['Retry-After']).to be_present
    expect(json['retry_after_seconds']).to be_positive
  end

  describe 'POST /api/v1/password_resets' do
    let(:request_params) { { email: 'unknown@example.com' } }

    it 'limits password reset requests to five per IP' do
      5.times do
        post '/api/v1/password_resets',
             params: request_params,
             headers: headers

        expect(response).to have_http_status(:ok)
      end

      post '/api/v1/password_resets',
           params: request_params,
           headers: headers

      expect_throttled_response
    end

    it 'does not throttle another IP address' do
      5.times do
        post '/api/v1/password_resets',
             params: request_params,
             headers: headers
      end

      post '/api/v1/password_resets',
           params: request_params,
           headers: { 'REMOTE_ADDR' => '203.0.113.11' }

      expect(response).to have_http_status(:ok)
    end

    it 'cannot be bypassed by supplying an authorization header' do
      5.times do |index|
        post '/api/v1/password_resets',
             params: request_params,
             headers: headers.merge(
               'Authorization' => "Bearer invalid-#{index}"
             )

        expect(response).to have_http_status(:ok)
      end

      post '/api/v1/password_resets',
           params: request_params,
           headers: headers.merge(
             'Authorization' => 'Bearer another-invalid-token'
           )

      expect_throttled_response
    end
  end

  describe 'POST /api/v1/password_resets/confirm' do
    let(:request_params) do
      {
        token: 'invalid-token',
        password: 'test-password-123',
        password_confirmation: 'test-password-123',
      }
    end

    it 'limits reset confirmation attempts to ten per IP' do
      10.times do
        post '/api/v1/password_resets/confirm',
             params: request_params,
             headers: headers

        expect(response).to have_http_status(:unprocessable_entity)
      end

      post '/api/v1/password_resets/confirm',
           params: request_params,
           headers: headers

      expect_throttled_response
    end
  end

  describe 'POST /api/v1/user_invitations/accept' do
    let(:request_params) do
      {
        token: 'invalid-token',
        user: {
          first_name: 'Jane',
          last_name: 'Staff',
          password: 'test-password-123',
          password_confirmation: 'test-password-123',
        },
      }
    end

    it 'limits invitation acceptance attempts to ten per IP' do
      10.times do
        post '/api/v1/user_invitations/accept',
             params: request_params,
             headers: headers

        expect(response).to have_http_status(:unprocessable_entity)
      end

      post '/api/v1/user_invitations/accept',
           params: request_params,
           headers: headers

      expect_throttled_response
    end
  end
end
