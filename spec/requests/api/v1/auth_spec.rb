require 'rails_helper'

RSpec.describe 'Api::V1::Auth', type: :request do
  let!(:account) { Account.create!(business_name: 'Test Co') }
  let!(:user) do
    account.users.create!(
      first_name: 'Owner',
      last_name: 'User',
      email: 'owner@example.com',
      role: 'owner',
      password: 'test-password-123',
      password_confirmation: 'test-password-123'
    )
  end

  describe 'POST /api/v1/register' do
    let(:registration_params) do
      {
        account: {
          business_name: 'New Business',
          timezone: 'America/Chicago',
        },
        user: {
          first_name: 'Jane',
          last_name: 'Doe',
          email: 'jane@example.com',
          password: 'test-password-123',
          password_confirmation: 'test-password-123',
        },
      }
    end

    it 'initializes onboarding for newly registered accounts' do
      post '/api/v1/register', params: registration_params

      expect(response).to have_http_status(:created)

      owner = User.find_by!(email: 'jane@example.com')

      expect(owner.account.onboarding_step).to eq(0)
      expect(owner.account).to be_onboarding_required
    end

    it 'returns onboarding progress through the account endpoint' do
      post '/api/v1/register', params: registration_params

      token = json['token']

      get '/api/v1/account',
          headers: { 'Authorization' => "Bearer #{token}" }

      expect(response).to have_http_status(:ok)
      expect(json).to include(
        'onboarding_step' => 0,
        'onboarding_required' => true
      )
    end

    it 'ignores submitted onboarding progress during registration' do
      registration_params[:account][:onboarding_step] = 6

      post '/api/v1/register', params: registration_params

      expect(response).to have_http_status(:created)

      owner = User.find_by!(email: 'jane@example.com')

      expect(owner.account.onboarding_step).to eq(0)
    end

    it 'creates an account and an active owner' do
      expect do
        post '/api/v1/register', params: registration_params
      end.to change(Account, :count).by(1)
                                    .and change(User, :count).by(1)

      expect(response).to have_http_status(:created)

      owner = User.find_by!(email: 'jane@example.com')

      expect(owner).to be_owner
      expect(owner).to be_active
      expect(owner.account.business_name).to eq('New Business')
      expect(owner.account.timezone).to eq('America/Chicago')
      expect(owner.authenticate('test-password-123')).to eq(owner)

      expect(json['token']).to be_present
      expect(json['user']).to include(
        'id' => owner.id,
        'account_id' => owner.account_id,
        'role' => 'owner',
        'email' => owner.email
      )
      expect(json['user']).not_to have_key('password_digest')
    end

    it 'requires a first name' do
      registration_params[:user].delete(:first_name)

      expect do
        post '/api/v1/register', params: registration_params
      end.not_to change(Account, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'first_name')).to be_present
      expect(json['token']).to be_nil
    end

    it 'requires a last name' do
      registration_params[:user].delete(:last_name)

      expect do
        post '/api/v1/register', params: registration_params
      end.not_to change(Account, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'last_name')).to be_present
      expect(json['token']).to be_nil
    end

    it 'rejects whitespace-only names' do
      registration_params[:user].merge!(
        first_name: '   ',
        last_name: '   '
      )

      post '/api/v1/register', params: registration_params

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'first_name')).to be_present
      expect(json.dig('error', 'details', 'last_name')).to be_present
    end

    it 'rolls back account and user creation when name validation fails' do
      registration_params[:user][:first_name] = ''

      expect do
        post '/api/v1/register', params: registration_params
      end.to change(Account, :count).by(0)
                                    .and change(User, :count).by(0)

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'returns a token that can access authenticated endpoints' do
      post '/api/v1/register', params: registration_params

      token = json['token']

      get '/api/v1/me',
          headers: { 'Authorization' => "Bearer #{token}" }

      expect(response).to have_http_status(:ok)
      expect(json['email']).to eq('jane@example.com')
      expect(json['role']).to eq('owner')
    end

    it 'normalizes the owner information' do
      registration_params[:user].merge!(
        first_name: '  jane  ',
        last_name: '  doe  ',
        email: '  JANE@EXAMPLE.COM  '
      )

      post '/api/v1/register', params: registration_params

      expect(response).to have_http_status(:created)
      expect(json['user']).to include(
        'first_name' => 'Jane',
        'last_name' => 'Doe',
        'email' => 'jane@example.com'
      )
    end

    it 'rejects duplicate email addresses and rolls back account creation' do
      registration_params[:user][:email] = user.email.upcase

      expect do
        post '/api/v1/register', params: registration_params
      end.not_to change(Account, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'email')).to be_present
      expect(json['token']).to be_nil
    end

    it 'rejects invalid email addresses' do
      registration_params[:user][:email] = 'invalid-email'

      post '/api/v1/register', params: registration_params

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'email')).to be_present
    end

    it 'rejects passwords shorter than 15 characters' do
      registration_params[:user].merge!(
        password: 'short',
        password_confirmation: 'short'
      )

      expect do
        post '/api/v1/register', params: registration_params
      end.not_to change(Account, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'password')).to be_present
    end

    it 'rejects missing passwords' do
      registration_params[:user].delete(:password)

      post '/api/v1/register', params: registration_params

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'password')).to be_present
    end

    it 'requires password confirmation' do
      registration_params[:user].delete(:password_confirmation)

      post '/api/v1/register', params: registration_params

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'password_confirmation')).to be_present
    end

    it 'rejects mismatched password confirmation' do
      registration_params[:user][:password_confirmation] = 'different-password-123'

      post '/api/v1/register', params: registration_params

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'password_confirmation')).to be_present
    end

    it 'requires a business name' do
      registration_params[:account][:business_name] = ''

      expect do
        post '/api/v1/register', params: registration_params
      end.not_to change(User, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'business_name')).to be_present
    end

    it 'rejects invalid timezones' do
      registration_params[:account][:timezone] = 'Invalid/Timezone'

      post '/api/v1/register', params: registration_params

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'timezone')).to be_present
    end

    it 'ignores submitted roles, account IDs, and active status' do
      registration_params[:user].merge!(
        role: 'staff',
        account_id: account.id,
        active: false
      )

      post '/api/v1/register', params: registration_params

      expect(response).to have_http_status(:created)

      owner = User.find_by!(email: 'jane@example.com')

      expect(owner).to be_owner
      expect(owner).to be_active
      expect(owner.account_id).not_to eq(account.id)
    end
  end

  describe 'POST /api/v1/login' do
    it 'returns a token for valid credentials' do
      post '/api/v1/login', params: { email: user.email, password: 'test-password-123' }

      expect(response).to have_http_status(:ok)
      expect(json['token']).to be_present
      expect(json['user']).to include('id' => user.id, 'email' => user.email)
    end

    it 'returns unauthorized for invalid credentials' do
      post '/api/v1/login', params: { email: user.email, password: 'wrong' }

      expect(response).to have_http_status(:unauthorized)
      expect(json['error']).to be_present
      expect(json.dig('error', 'message')).to be_present
    end

    it 'does not issue a token to a deactivated user' do
      user.update!(active: false)

      post '/api/v1/login',
           params: {
             email: user.email,
             password: 'test-password-123',
           }

      expect(response).to have_http_status(:forbidden)
      expect(json['token']).to be_nil
      expect(json.dig('error', 'code')).to eq('account_deactivated')
      expect(json.dig('error', 'message')).to eq(
        'Your account has been deactivated. Contact your account owner for access.'
      )
    end

    it 'does not reveal deactivation when the password is incorrect' do
      user.update!(active: false)

      post '/api/v1/login',
           params: {
             email: user.email,
             password: 'wrong',
           }

      expect(response).to have_http_status(:unauthorized)
      expect(json['token']).to be_nil
      expect(json.dig('error', 'code')).to eq('invalid_credentials')
      expect(json.dig('error', 'message')).to eq('Invalid email or password.')
    end
  end
end
