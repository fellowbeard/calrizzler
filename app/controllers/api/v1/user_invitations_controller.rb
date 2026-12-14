class Api::V1::UserInvitationsController < Api::V1::BaseController
  skip_before_action :require_current_user, only: :accept
  before_action :require_owner, only: [:index, :create]

  def index
    invitations = current_account.user_invitations.order(created_at: :desc)

    render json: invitations.map { |invitation| UserInvitationSerializer.new(invitation).as_json }
  end

  def create
    token_data = SecureToken.generate
    invitation = build_invitation(token_data)

    saved = current_account.with_lock do
      invitation.save
    end

    return render_validation_errors(invitation) unless saved
    return unless deliver_invitation(invitation, token_data[:token])

    render json: UserInvitationSerializer.new(invitation).as_json, status: :created
  end

  def accept
    invitation = find_invitation

    return render_invalid_invitation unless invitation

    user = invitation.with_lock do
      next unless invitation.usable?

      accept_invitation(invitation)
    end

    return render_unusable_invitation unless user

    render json: UserSerializer.new(user).as_json, status: :created
  rescue ActiveRecord::RecordInvalid => e
    render_validation_errors(e.record)
  rescue ActiveRecord::RecordNotUnique
    render_duplicate_email
  end

  private

  def build_invitation(token_data)
    UserInvitation.new(
      account: current_account,
      invited_by: current_user,
      email: invitation_params[:email],
      role: invitation_role,
      token_digest: token_data[:digest],
      expires_at: 2.days.from_now
    )
  end

  def deliver_invitation(invitation, token)
    UserInvitationMailer
      .with(invitation: invitation, token: token)
      .invite
      .deliver_now

    true
  rescue Net::SMTPError, IOError, SystemCallError, SocketError, Timeout::Error => e
    handle_delivery_failure(invitation, e)
    false
  end

  def handle_delivery_failure(invitation, exception)
    invitation.with_lock do
      invitation.update!(expires_at: Time.current) unless invitation.accepted?
    end

    Rails.logger.error("Invitation delivery failed: #{exception.class}")

    render_error(
      code: 'invitation_delivery_failed',
      message: 'We could not send the invitation. Please try again.',
      status: :service_unavailable
    )
  end

  def find_invitation
    token = params.require(:token)

    return unless token.is_a?(String)

    UserInvitation.find_by(
      token_digest: SecureToken.digest(token)
    )
  end

  def accept_invitation(invitation)
    user = User.new(
      account: invitation.account,
      first_name: accept_params[:first_name],
      last_name: accept_params[:last_name],
      email: invitation.email,
      role: invitation.role,
      password: accept_params[:password],
      password_confirmation: accept_params[:password_confirmation],
      active: true
    )

    user.save!(context: :registration)

    invitation.update!(accepted_at: Time.current)

    user
  end

  def render_invalid_invitation
    render_error(
      code: 'invalid_invitation',
      message: 'Invitation is invalid.',
      status: :unprocessable_entity
    )
  end

  def render_unusable_invitation
    render_error(
      code: 'invalid_invitation',
      message: 'Invitation has expired or has already been accepted.',
      status: :unprocessable_entity
    )
  end

  def invitation_params
    params.expect(invitation: [:email])
  end

  def invitation_role
    role = params.dig(:invitation, :role)

    role if role.is_a?(String)
  end

  def accept_params
    params.require(:user).permit(
      :first_name,
      :last_name,
      :password,
      :password_confirmation
    )
  end
end
