FactoryBot.define do
  factory :password_reset do
    association :user

    token_digest { SecureToken.generate[:digest] }
    expires_at { 1.hour.from_now }
    used_at { nil }

    trait :expired do
      expires_at { 1.minute.ago }
    end

    trait :used do
      used_at { 1.minute.ago }
    end
  end
end
