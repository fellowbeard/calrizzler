class Api::V1::PasswordResetsController < Api::V1::BaseController
  skip_before_action :require_current_user, only: [:create, :confirm]

  RESET_EXPIRATION = 1.hour

  def create
    user = User.active.find_by(email: normalized_email)

    create_password_reset(user) if user

    render json: {
      message: 'If an account exists for that email, password reset instructions have been sent.',
    }, status: :ok
  end

  def confirm
    reset = find_password_reset

    return render_invalid_token unless reset&.usable?
    return render_missing_password if password_params[:password].blank?
    return render_invalid_token unless reset_password!(reset)

    render json: {
      message: 'Password has been reset successfully.',
    }, status: :ok
  rescue ActiveRecord::RecordInvalid => e
    render_validation_errors(e.record)
  end

  private

  def normalized_email
    TextFormatter.email(params[:email])
  end

  def password_params
    params.permit(:password, :password_confirmation)
  end

  def create_password_reset(user)
    token_data = SecureToken.generate

    reset = user.with_lock do
      next unless user.active?

      user.password_resets.create!(
        token_digest: token_data[:digest],
        expires_at: RESET_EXPIRATION.from_now
      )
    end

    return unless reset

    PasswordResetMailer.with(
      password_reset: reset,
      token: token_data[:token]
    ).reset_password.deliver_later
  end

  def find_password_reset
    PasswordReset.find_by(
      token_digest: SecureToken.digest(params[:token].to_s)
    )
  end

  def render_invalid_token
    render_error(
      code: 'invalid_token',
      message: 'Invalid or expired password reset token.',
      status: :unprocessable_entity
    )
  end

  def reset_password!(reset)
    user = reset.user

    user.with_lock do
      reset.reload

      next false unless user.active? && reset.usable?

      user.update!(password_params)

      true
    end
  end

  def render_missing_password
    render_error(
      code: 'validation_failed',
      message: 'Validation failed.',
      status: :unprocessable_entity,
      details: { password: ["can't be blank"] }
    )
  end
end
