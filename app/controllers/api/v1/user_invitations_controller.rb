class Api::V1::UserInvitationsController < Api::V1::BaseController
  skip_before_action :require_current_user, only: :accept
  before_action :require_owner, only: [:index, :create]

  def index
    invitations = current_account.user_invitations.order(created_at: :desc)

    render json: invitations.map { |invitation| invitation_json(invitation) }
  end

  def create
    token_data = SecureToken.generate

    invitation = UserInvitation.new(
      account: current_account,
      invited_by: current_user,
      email: invitation_params[:email],
      role: invitation_params[:role],
      token_digest: token_data[:digest],
      expires_at: 2.days.from_now
    )

    if invitation.save
      UserInvitationMailer
        .with(invitation: invitation, token: token_data[:token])
        .invite
        .deliver_now

      render json: invitation_json(invitation), status: :created
    else
      render_validation_errors(invitation)
    end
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
    render_error(
      code: 'validation_failed',
      message: 'Validation failed.',
      status: :unprocessable_entity,
      details: { email: ['has already been taken'] }
    )
  end

  private

  def find_invitation
    token = params.require(:token)

    UserInvitation.find_by(
      token_digest: SecureToken.digest(token)
    )
  end

  def accept_invitation(invitation)
    user = nil

    User.transaction do
      user = User.create!(
        account: invitation.account,
        first_name: accept_params[:first_name],
        last_name: accept_params[:last_name],
        email: invitation.email,
        role: invitation.role,
        password: accept_params[:password],
        password_confirmation: accept_params[:password_confirmation]
      )

      invitation.update!(accepted_at: Time.current)
    end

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
    invitation = params.require(:invitation)

    {
      email: invitation[:email],
      role: invitation[:role],
    }
  end

  def accept_params
    params.require(:user).permit(
      :first_name,
      :last_name,
      :password,
      :password_confirmation
    )
  end

  def invitation_json(invitation)
    invitation.as_json(
      only: [
        :id,
        :account_id,
        :invited_by_id,
        :email,
        :role,
        :expires_at,
        :accepted_at,
        :created_at,
        :updated_at,
      ]
    )
  end
end
