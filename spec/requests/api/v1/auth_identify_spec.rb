require 'rails_helper'

RSpec.describe 'Email identification', type: :request do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:unknown_email) { 'new-member@example.com' }

  def identify(email, headers: {})
    post '/api/v1/auth/identify',
         params: { email: email },
         headers: headers,
         as: :json
  end

  def expect_next_step(step)
    expect(response).to have_http_status(:ok)
    expect(json).to eq('next_step' => step)
  end

  def create_invitation(**attributes)
    create(
      :user_invitation,
      account: account,
      invited_by: user,
      email: unknown_email,
      **attributes
    )
  end

  describe 'POST /api/v1/auth/identify' do
    it 'routes an existing active user to login' do
      identify(user.email)

      expect_next_step('login')
    end

    it 'routes an inactive user to login without exposing account status' do
      user.update!(active: false)

      identify(user.email)

      expect_next_step('login')
    end

    it 'routes an unregistered email to registration' do
      identify(unknown_email)

      expect_next_step('register')
    end

    it 'normalizes existing email addresses' do
      identify("  #{user.email.upcase}  ")

      expect_next_step('login')
    end

    it 'normalizes unregistered email addresses' do
      identify("  #{unknown_email.upcase}  ")

      expect_next_step('register')
    end

    it 'routes a pending invitation to invitation instructions' do
      create_invitation

      identify(unknown_email)

      expect_next_step('invitation')
    end

    it 'normalizes email addresses when checking invitations' do
      create_invitation

      identify("  #{unknown_email.upcase}  ")

      expect_next_step('invitation')
    end

    it 'ignores expired invitations' do
      create_invitation(expires_at: 1.minute.ago)

      identify(unknown_email)

      expect_next_step('register')
    end

    it 'ignores accepted invitations without an existing user' do
      create_invitation(accepted_at: Time.current)

      identify(unknown_email)

      expect_next_step('register')
    end

    it 'prioritizes an existing user over an outstanding invitation' do
      create_invitation

      create(
        :user,
        account: account,
        email: unknown_email
      )

      identify(unknown_email)

      expect_next_step('login')
    end

    it 'does not require authentication' do
      identify(unknown_email)

      expect_next_step('register')
    end

    it 'does not issue an authentication token or expose user information' do
      identify(user.email)

      expect_next_step('login')
      expect(json).not_to have_key('token')
      expect(json).not_to have_key('user')
      expect(json).not_to have_key('account')
    end

    it 'prevents caching of successful identification responses' do
      identify(user.email)

      expect(response.headers['Cache-Control']).to include('no-store')
    end

    it 'does not create accounts, users or invitations' do
      expect do
        identify(unknown_email)
      end.to change(Account, :count).by(0)
                                    .and change(User, :count).by(0)
                                    .and change(UserInvitation, :count).by(0)

      expect_next_step('register')
    end

    it 'does not send an invitation email' do
      create_invitation

      expect do
        identify(unknown_email)
      end.not_to change(ActionMailer::Base.deliveries, :count)

      expect_next_step('invitation')
    end

    it 'rejects a missing email' do
      post '/api/v1/auth/identify', params: {}, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'code')).to eq('validation_failed')
      expect(json.dig('error', 'details', 'email')).to be_present
    end

    [
      nil,
      '',
      '   ',
      'invalid-email',
      'example@',
      '@example.com',
      'jane doe@example.com',
      "#{'a' * 250}@example.com",
      123,
      true,
      ['jane@example.com'],
      { address: 'jane@example.com' },
    ].each do |invalid_email|
      it "rejects invalid email input: #{invalid_email.inspect}" do
        identify(invalid_email)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(json.dig('error', 'code')).to eq('validation_failed')
        expect(json.dig('error', 'details', 'email')).to be_present
        expect(json).not_to have_key('next_step')
      end
    end
  end

  describe 'identification rate limits' do
    let(:headers) { { 'REMOTE_ADDR' => '203.0.113.10' } }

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

    it 'limits identification requests to ten per IP' do
      10.times do
        identify(unknown_email, headers: headers)

        expect(response).to have_http_status(:ok)
      end

      identify(unknown_email, headers: headers)

      expect_throttled_response
    end

    it 'does not throttle another IP address' do
      10.times do
        identify(unknown_email, headers: headers)
      end

      identify(
        unknown_email,
        headers: { 'REMOTE_ADDR' => '203.0.113.11' }
      )

      expect_next_step('register')
    end

    it 'cannot be bypassed by changing the authorization header' do
      10.times do |index|
        identify(
          unknown_email,
          headers: headers.merge(
            'Authorization' => "Bearer invalid-#{index}"
          )
        )

        expect(response).to have_http_status(:ok)
      end

      identify(
        unknown_email,
        headers: headers.merge(
          'Authorization' => 'Bearer another-invalid-token'
        )
      )

      expect_throttled_response
    end

    it 'counts invalid email submissions toward the rate limit' do
      10.times do
        identify('invalid-email', headers: headers)

        expect(response).to have_http_status(:unprocessable_entity)
      end

      identify(unknown_email, headers: headers)

      expect_throttled_response
    end
  end
end
