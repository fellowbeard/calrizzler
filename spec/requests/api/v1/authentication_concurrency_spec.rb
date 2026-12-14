require 'rails_helper'
require 'timeout'

RSpec.describe 'Authentication concurrency', type: :request do
  self.use_transactional_tests = false

  let(:password) { 'test-password-123' }
  let(:first_password) { 'first-new-password-123' }
  let(:second_password) { 'second-new-password-123' }

  before do
    @account = create(:account)
    @user = create(:user, account: @account)
  end

  after do
    @account&.reload&.destroy!
  end

  def concurrent_requests(*operations)
    ready = Queue.new
    start = Queue.new

    threads = operations.map do |operation|
      request_thread(operation, ready, start)
    end

    Timeout.timeout(15) do
      operations.size.times { ready.pop }
      operations.size.times { start << true }

      threads.map(&:value)
    end
  ensure
    cleanup_threads(threads)
  end

  def request_thread(operation, ready, start)
    Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        session = ActionDispatch::Integration::Session.new(
          Rails.application
        )

        ready << true
        start.pop

        operation.call(session)

        session.response.status
      end
    end
  end

  def cleanup_threads(threads)
    threads&.each do |thread|
      thread.kill if thread.alive?
      thread.join
    end
  end

  def create_reset_token
    token_data = SecureToken.generate

    create(
      :password_reset,
      user: @user,
      token_digest: token_data[:digest]
    )

    token_data[:token]
  end

  def reset_operation(token, new_password)
    lambda do |session|
      session.post(
        '/api/v1/password_resets/confirm',
        params: {
          token: token,
          password: new_password,
          password_confirmation: new_password,
        },
        as: :json
      )
    end
  end

  def password_change_operation(new_password)
    request_headers = auth_headers(@user)
    user_id = @user.id
    current_password = password

    lambda do |session|
      session.patch(
        "/api/v1/users/#{user_id}",
        headers: request_headers,
        params: {
          user: {
            current_password: current_password,
            password: new_password,
            password_confirmation: new_password,
          },
        },
        as: :json
      )
    end
  end

  def invitation_operation(token)
    lambda do |session|
      session.post(
        '/api/v1/user_invitations/accept',
        params: {
          token: token,
          user: {
            first_name: 'Jane',
            last_name: 'Staff',
            password: password,
            password_confirmation: password,
          },
        },
        as: :json
      )
    end
  end

  def expect_single_password_change(statuses)
    expect(statuses.sort).to eq([200, 422])

    expected_password, rejected_password = password_outcomes(statuses)

    expect_password_state(expected_password, rejected_password)
  end

  def password_outcomes(statuses)
    if statuses.first == 200
      [first_password, second_password]
    else
      [second_password, first_password]
    end
  end

  def expect_password_state(expected_password, rejected_password)
    @user.reload

    expect(@user.authenticate(expected_password)).to be_truthy
    expect(@user.authenticate(rejected_password)).to be_falsey
    expect(@user.authenticate(password)).to be_falsey
  end

  it 'allows only one confirmation using the same reset token' do
    token = create_reset_token

    statuses = concurrent_requests(
      reset_operation(token, first_password),
      reset_operation(token, second_password)
    )

    expect_single_password_change(statuses)
    expect(@user.password_resets.where(used_at: nil)).to be_empty
  end

  it 'allows only one confirmation using different reset tokens' do
    first_token = create_reset_token
    second_token = create_reset_token

    statuses = concurrent_requests(
      reset_operation(first_token, first_password),
      reset_operation(second_token, second_password)
    )

    expect_single_password_change(statuses)
    expect(@user.password_resets.where(used_at: nil)).to be_empty
  end

  it 'allows only one password change using the same current password' do
    create_reset_token

    statuses = concurrent_requests(
      password_change_operation(first_password),
      password_change_operation(second_password)
    )

    expect_single_password_change(statuses)
    expect(@user.password_resets.where(used_at: nil)).to be_empty
  end

  it 'allows only one acceptance of the same invitation' do
    token_data = SecureToken.generate

    invitation = create(
      :user_invitation,
      account: @account,
      invited_by: @user,
      token_digest: token_data[:digest]
    )

    statuses = concurrent_requests(
      invitation_operation(token_data[:token]),
      invitation_operation(token_data[:token])
    )

    expect(statuses.sort).to eq([201, 422])
    expect(invitation.reload).to be_accepted

    users = @account.users.where(email: invitation.email)

    expect(users.count).to eq(1)
    expect(users.first.role).to eq('staff')
    expect(users.first).to be_active
  end
end
