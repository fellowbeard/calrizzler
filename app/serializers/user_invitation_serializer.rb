class UserInvitationSerializer
  def initialize(invitation)
    @invitation = invitation
  end

  def as_json(*)
    {
      id: @invitation.id,
      account_id: @invitation.account_id,
      invited_by_id: @invitation.invited_by_id,
      email: @invitation.email,
      role: @invitation.role,
      expires_at: @invitation.expires_at,
      accepted_at: @invitation.accepted_at,
      created_at: @invitation.created_at,
      updated_at: @invitation.updated_at,
    }
  end
end
