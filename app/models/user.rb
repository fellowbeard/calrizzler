class User < ApplicationRecord
  has_secure_password

  ROLES = ['owner', 'staff', 'read_only'].freeze
  MINIMUM_PASSWORD_LENGTH = 15

  belongs_to :account

  has_one_attached :avatar

  has_many :notes, dependent: :destroy
  has_many :clients, dependent: :destroy
  has_many :appointments, dependent: :restrict_with_error
  has_many :user_working_hours, dependent: :destroy
  has_many :availability_blocks, dependent: :destroy
  has_many :user_invitations, foreign_key: :invited_by_id, inverse_of: :invited_by, dependent: :destroy
  has_many :password_resets, dependent: :destroy
  has_many :user_services, dependent: :destroy
  has_many :services, through: :user_services

  validates :email, uniqueness: true, presence: true
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true
  validates :role, inclusion: { in: ROLES }
  validates :first_name, :last_name, presence: true, on: :registration

  validate :avatar_must_be_valid

  validates :password,
            length: { minimum: MINIMUM_PASSWORD_LENGTH },
            if: :password_being_set?

  validates :password_confirmation,
            presence: true,
            if: :password_being_set?

  before_validation :format_user

  after_update :invalidate_password_resets, if: :saved_change_to_password_digest?

  scope :active, lambda { where(active: true) }

  def owner?
    role == 'owner'
  end

  def staff?
    role == 'staff'
  end

  def read_only?
    role == 'read_only'
  end

  def can_write?
    owner? || staff?
  end

  private

  def invalidate_password_resets
    password_resets.where(used_at: nil).find_each do |password_reset|
      password_reset.update!(used_at: Time.current)
    end
  end

  def password_being_set?
    new_record? || !password.nil?
  end

  def format_user
    self.first_name = TextFormatter.person_name(first_name)
    self.last_name = TextFormatter.person_name(last_name)
    self.email = TextFormatter.email(email)
    self.phone = TextFormatter.phone_number(phone)
  end

  def avatar_must_be_valid
    return unless avatar.attached?

    allowed_types = ['image/jpeg', 'image/png', 'image/webp']

    errors.add(:avatar, 'must be a JPEG, PNG, or WebP image') unless allowed_types.include?(avatar.blob.content_type)

    return unless avatar.blob.byte_size > 5.megabytes

    errors.add(:avatar, 'must be smaller than 5 MB')
  end
end
