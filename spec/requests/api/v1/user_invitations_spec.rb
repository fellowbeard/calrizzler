require 'rails_helper'

RSpec.describe 'Api::V1::UserInvitations', type: :request do
  let(:account) { create(:account) }
  let(:owner) { create(:user, account: account) }
  let(:staff) { create(:user, :staff, account: account) }

  let(:owner_headers) do
    { 'Authorization' => "Bearer #{JwtService.encode(user_id: owner.id)}" }
  end

  let(:staff_headers) do
    { 'Authorization' => "Bearer #{JwtService.encode(user_id: staff.id)}" }
  end

  let(:token_data) { SecureToken.generate }

  let(:invitation) do
    create(
      :user_invitation,
      account: account,
      invited_by: owner,
      token_digest: token_data[:digest]
    )
  end

  let(:accept_params) do
    {
      token: token_data[:token],
      user: {
        first_name: 'Jane',
        last_name: 'Staff',
        password: 'test-password-123',
        password_confirmation: 'test-password-123',
      },
    }
  end

  describe 'GET /api/v1/user_invitations' do
    it 'returns only invitations belonging to the current account' do
      own_invitation = invitation
      other_invitation = create(:user_invitation)

      get '/api/v1/user_invitations', headers: owner_headers

      expect(response).to have_http_status(:ok)
      expect(json.pluck('id')).to include(own_invitation.id)
      expect(json.pluck('id')).not_to include(other_invitation.id)
    end

    it 'does not expose token digests' do
      invitation

      get '/api/v1/user_invitations', headers: owner_headers

      expect(response).to have_http_status(:ok)
      expect(json.first).not_to have_key('token_digest')
    end

    it 'prevents staff from viewing invitations' do
      get '/api/v1/user_invitations', headers: staff_headers

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST /api/v1/user_invitations' do
    let(:invitation_params) do
      {
        invitation: {
          email: 'newstaff@example.com',
          role: 'staff',
        },
      }
    end

    it 'rejects missing invitation parameters' do
      post '/api/v1/user_invitations',
           params: {},
           headers: owner_headers

      expect(response).to have_http_status(:bad_request)
      expect(json.dig('error', 'code')).to eq('bad_request')
    end

    it 'rejects malformed invitation parameters' do
      post '/api/v1/user_invitations',
           params: { invitation: 'invalid' },
           headers: owner_headers

      expect(response).to have_http_status(:bad_request)
    end

    it 'rejects a non-scalar email parameter' do
      invitation_params[:invitation][:email] = ['staff@example.com']

      expect do
        post '/api/v1/user_invitations',
             params: invitation_params,
             headers: owner_headers
      end.not_to change(UserInvitation, :count)

      expect(response).to have_http_status(:bad_request)
    end

    it 'rejects a non-scalar role parameter' do
      invitation_params[:invitation][:role] = ['owner']

      expect do
        post '/api/v1/user_invitations',
             params: invitation_params,
             headers: owner_headers
      end.not_to change(UserInvitation, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'role')).to be_present
    end

    it 'allows an owner to invite a staff member' do
      headers = owner_headers

      expect do
        post '/api/v1/user_invitations',
             params: invitation_params,
             headers: headers
      end.to change(UserInvitation, :count).by(1)
                                           .and change { ActionMailer::Base.deliveries.count }.by(1)

      expect(response).to have_http_status(:created)

      created_invitation = UserInvitation.find(json['id'])

      expect(created_invitation.account).to eq(account)
      expect(created_invitation.invited_by).to eq(owner)
      expect(created_invitation.role).to eq('staff')
      expect(created_invitation).to be_usable
      expect(json).not_to have_key('token_digest')
    end

    it 'normalizes invitation email addresses' do
      invitation_params[:invitation][:email] = '  NEWSTAFF@EXAMPLE.COM  '

      post '/api/v1/user_invitations',
           params: invitation_params,
           headers: owner_headers

      expect(response).to have_http_status(:created)
      expect(json['email']).to eq('newstaff@example.com')
    end

    it 'prevents owners from inviting another owner' do
      invitation_params[:invitation][:role] = 'owner'

      post '/api/v1/user_invitations',
           params: invitation_params,
           headers: owner_headers

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'role')).to be_present
    end

    it 'rejects email addresses belonging to existing users' do
      invitation_params[:invitation][:email] = owner.email.upcase

      post '/api/v1/user_invitations',
           params: invitation_params,
           headers: owner_headers

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'email')).to be_present
    end

    it 'prevents staff from creating invitations' do
      post '/api/v1/user_invitations',
           params: invitation_params,
           headers: staff_headers

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST /api/v1/user_invitations/accept' do
    before { invitation }

    it 'creates a user and marks the invitation as accepted' do
      expect do
        post '/api/v1/user_invitations/accept', params: accept_params
      end.to change(User, :count).by(1)

      expect(response).to have_http_status(:created)

      invited_user = User.find_by!(email: invitation.email)

      expect(invited_user.account).to eq(account)
      expect(invited_user).to be_staff
      expect(invited_user).to be_active
      expect(invitation.reload).to be_accepted
      expect(json).not_to have_key('password_digest')
      expect(json).not_to have_key('token_digest')
    end

    it 'ignores submitted account IDs, email addresses, and roles' do
      other_account = create(:account)

      accept_params[:user].merge!(
        account_id: other_account.id,
        email: 'different@example.com',
        role: 'owner'
      )

      post '/api/v1/user_invitations/accept', params: accept_params

      expect(response).to have_http_status(:created)

      invited_user = User.find_by!(email: invitation.email)

      expect(invited_user.account).to eq(account)
      expect(invited_user).to be_staff
    end

    it 'rejects invalid invitation tokens' do
      accept_params[:token] = 'invalid-token'

      post '/api/v1/user_invitations/accept', params: accept_params

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'code')).to eq('invalid_invitation')
    end

    it 'rejects expired invitations' do
      invitation.update!(expires_at: 1.day.ago)

      post '/api/v1/user_invitations/accept', params: accept_params

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'code')).to eq('invalid_invitation')
    end

    it 'prevents invitations from being accepted twice' do
      post '/api/v1/user_invitations/accept', params: accept_params

      expect(response).to have_http_status(:created)

      expect do
        post '/api/v1/user_invitations/accept', params: accept_params
      end.not_to change(User, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'code')).to eq('invalid_invitation')
    end

    it 'does not consume the invitation when password validation fails' do
      accept_params[:user].merge!(
        password: 'short',
        password_confirmation: 'short'
      )

      expect do
        post '/api/v1/user_invitations/accept', params: accept_params
      end.not_to change(User, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(invitation.reload).to be_usable
      expect(json.dig('error', 'details', 'password')).to be_present
    end
  end
end
