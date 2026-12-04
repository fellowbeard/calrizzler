class UserSerializer
  def initialize(user)
    @user = user
  end

  def as_json(*)
    {
      id: @user.id,
      account_id: @user.account_id,
      role: @user.role,
      first_name: @user.first_name,
      last_name: @user.last_name,
      email: @user.email,
    }
  end

  def profile_json(avatar_url: nil)
    as_json.merge(
      phone: @user.phone,
      bio: @user.bio,
      active: @user.active,
      avatar_url: avatar_url
    )
  end
end
