require 'rails_helper'

RSpec.describe 'Authentication lifecycle', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:owner) { create(:user, account: account) }
  let(:headers) { auth_headers(owner) }
  let(:password) { 'test-password-123' }
  let(:new_password) { 'new-test-password-123' }
  let(:email) { 'new-staff@example.com' }

  def send_invitation(invitation_email = email, request_headers = headers)
    post '/api/v1/user_invitations',
         headers: request_headers,
         params: {
           invitation: {
             email: invitation_email,
             role: 'staff',
           },
         }
  end

  def request_password_reset(reset_email)
    post '/api/v1/password_resets',
         params: { email: reset_email }
  end

  def change_password(user, current_password: password)
    patch "/api/v1/users/#{user.id}",
          headers: auth_headers(user),
          params: {
            user: {
              current_password: current_password,
              password: new_password,
              password_confirmation: new_password,
            },
          }
  end

  def login(user, submitted_password)
    post '/api/v1/login',
         params: {
           email: user.email,
           password: submitted_password,
         }
  end

  describe 'invitation lifecycle' do
    let(:token_data) { SecureToken.generate }

    let(:invitation) do
      create(
        :user_invitation,
        account: account,
        invited_by: owner,
        token_digest: token_data[:digest]
      )
    end

    let(:acceptance_params) do
      {
        token: token_data[:token],
        user: {
          first_name: 'Jane',
          last_name: 'Staff',
          password: password,
          password_confirmation: password,
        },
      }
    end

    it 'rejects duplicate pending invitations' do
      send_invitation

      expect(response).to have_http_status(:created)

      expect do
        send_invitation
      end.not_to change(UserInvitation, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json.dig('error', 'details', 'email')).to include(
        'already has a pending invitation'
      )
    end

    it 'rejects duplicate invitations with differently formatted emails' do
      send_invitation

      expect(response).to have_http_status(:created)

      expect do
        send_invitation("  #{email.upcase}  ")
      end.not_to change(UserInvitation, :count)

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'allows another invitation after the previous one expires' do
      send_invitation

      expect(response).to have_http_status(:created)

      account.user_invitations.find_by!(email: email).update!(
        expires_at: 1.minute.ago
      )

      expect do
        send_invitation
      end.to change(UserInvitation, :count).by(1)

      expect(response).to have_http_status(:created)
    end

    it 'allows independent invitations from different accounts' do
      other_owner = create(:user)

      send_invitation

      expect(response).to have_http_status(:created)

      expect do
        send_invitation(email, auth_headers(other_owner))
      end.to change(UserInvitation, :count).by(1)

      expect(response).to have_http_status(:created)
    end

    it 'rejects acceptance without a first name' do
      invitation

      acceptance_params[:user][:first_name] = ''

      expect do
        post '/api/v1/user_invitations/accept',
             params: acceptance_params
      end.not_to change(User, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(invitation.reload).to be_usable
    end

    it 'rejects acceptance without a last name' do
      invitation

      acceptance_params[:user][:last_name] = ''

      expect do
        post '/api/v1/user_invitations/accept',
             params: acceptance_params
      end.not_to change(User, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(invitation.reload).to be_usable
    end

    it 'rejects a non-scalar invitation token' do
      invitation

      acceptance_params[:token] = { invalid: 'token' }

      post '/api/v1/user_invitations/accept',
           params: acceptance_params

      expect(response).to have_http_status(:unprocessable_entity)
      expect(invitation.reload).to be_usable
    end

    it 'expires an invitation when email delivery fails' do
      allow(UserInvitationMailer).to receive(:with).and_raise(
        Net::SMTPServerBusy.new('Delivery unavailable')
      )

      expect do
        send_invitation
      end.to change(UserInvitation, :count).by(1)

      expect(response).to have_http_status(:service_unavailable)
      expect(json.dig('error', 'code')).to eq(
        'invitation_delivery_failed'
      )

      failed_invitation = account.user_invitations.find_by!(email: email)

      expect(failed_invitation).to be_expired
      expect(failed_invitation).not_to be_usable
    end

    it 'allows the owner to retry after a delivery failure' do
      allow(UserInvitationMailer).to receive(:with).and_raise(
        Net::SMTPServerBusy.new('Delivery unavailable')
      )

      send_invitation

      expect(response).to have_http_status(:service_unavailable)

      allow(UserInvitationMailer).to receive(:with).and_call_original

      expect do
        send_invitation
      end.to change(UserInvitation, :count).by(1)

      expect(response).to have_http_status(:created)
    end

    it 'allows an invited staff member to log in after acceptance' do
      invitation

      post '/api/v1/user_invitations/accept',
           params: acceptance_params

      expect(response).to have_http_status(:created)

      user = User.find_by!(email: invitation.email)

      login(user, password)

      expect(response).to have_http_status(:ok)
      expect(json['token']).to be_present
      expect(user.account_id).to eq(account.id)
      expect(user.role).to eq('staff')
    end
  end

  describe 'password recovery lifecycle' do
    let(:user) { create(:user, :staff, account: account) }
    let(:token_data) { SecureToken.generate }

    let(:reset) do
      create(
        :password_reset,
        user: user,
        token_digest: token_data[:digest]
      )
    end

    it 'normalizes email addresses before requesting a reset' do
      user

      expect do
        request_password_reset("  #{user.email.upcase}  ")
      end.to change(PasswordReset, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(user.password_resets.count).to eq(1)
    end

    it 'enqueues a password reset email' do
      user

      expect do
        request_password_reset(user.email)
      end.to have_enqueued_job(ActionMailer::MailDeliveryJob)

      expect(response).to have_http_status(:ok)
    end

    it 'does not create reset tokens for inactive users' do
      user.update!(active: false)

      expect do
        request_password_reset(user.email)
      end.not_to change(PasswordReset, :count)

      expect(response).to have_http_status(:ok)
    end

    it 'does not enqueue reset emails for inactive users' do
      user.update!(active: false)

      expect do
        request_password_reset(user.email)
      end.not_to have_enqueued_job(ActionMailer::MailDeliveryJob)
    end

    it 'returns the same response for inactive and unknown users' do
      user.update!(active: false)

      request_password_reset(user.email)

      expect(response).to have_http_status(:ok)

      inactive_response = response.parsed_body

      request_password_reset('unknown@example.com')

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq(inactive_response)
    end

    it 'rejects reset confirmation for an inactive user' do
      reset

      user.update!(active: false)

      post '/api/v1/password_resets/confirm',
           params: {
             token: token_data[:token],
             password: new_password,
             password_confirmation: new_password,
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(user.reload.authenticate(password)).to be_truthy
    end

    it 'allows login with the new password after recovery' do
      reset

      post '/api/v1/password_resets/confirm',
           params: {
             token: token_data[:token],
             password: new_password,
             password_confirmation: new_password,
           }

      expect(response).to have_http_status(:ok)

      login(user, new_password)

      expect(response).to have_http_status(:ok)
      expect(json['token']).to be_present
    end

    it 'rejects login with the old password after recovery' do
      reset

      post '/api/v1/password_resets/confirm',
           params: {
             token: token_data[:token],
             password: new_password,
             password_confirmation: new_password,
           }

      expect(response).to have_http_status(:ok)

      login(user, password)

      expect(response).to have_http_status(:unauthorized)
    end

    it 'invalidates outstanding reset tokens after a profile password change' do
      reset

      second_reset = create(:password_reset, user: user)

      change_password(user)

      expect(response).to have_http_status(:ok)
      expect(reset.reload).to be_used
      expect(second_reset.reload).to be_used
    end

    it 'preserves reset tokens when the current password is incorrect' do
      reset

      change_password(user, current_password: 'incorrect-password')

      expect(response).to have_http_status(:unprocessable_entity)
      expect(reset.reload).to be_usable
      expect(user.reload.authenticate(password)).to be_truthy
    end

    it 'preserves reset tokens after an ordinary profile update' do
      reset

      patch "/api/v1/users/#{user.id}",
            headers: auth_headers(user),
            params: {
              user: { first_name: 'Updated' },
            }

      expect(response).to have_http_status(:ok)
      expect(reset.reload).to be_usable
    end

    it 'rejects an old reset token after a profile password change' do
      reset

      change_password(user)

      expect(response).to have_http_status(:ok)

      post '/api/v1/password_resets/confirm',
           params: {
             token: token_data[:token],
             password: password,
             password_confirmation: password,
           }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(user.reload.authenticate(new_password)).to be_truthy
    end
  end
end
