class Account < ApplicationRecord
  ONBOARDING_STEPS = {
    welcome: 0,
    business_information: 1,
    business_hours: 2,
    spaces: 3,
    services: 4,
    invite_team: 5,
    completion: 6,
  }.freeze

  has_many :users, dependent: :destroy
  has_many :clients, dependent: :destroy
  has_many :appointments, dependent: :destroy
  has_many :working_hours, dependent: :destroy
  has_many :availability_blocks, dependent: :destroy
  has_many :resources, dependent: :destroy
  has_many :services, dependent: :destroy
  has_many :notes, through: :clients
  has_many :user_invitations, dependent: :destroy

  validates :business_name, presence: true
  validates :timezone, presence: true, inclusion: { in: ActiveSupport::TimeZone::MAPPING.values }
  validates :onboarding_step,
            inclusion: { in: ONBOARDING_STEPS.values },
            allow_nil: true

  def onboarding_required?
    !onboarding_step.nil?
  end

  def next_onboarding_step
    return unless onboarding_required?
    return if onboarding_step == ONBOARDING_STEPS[:completion]

    onboarding_step + 1
  end
end
