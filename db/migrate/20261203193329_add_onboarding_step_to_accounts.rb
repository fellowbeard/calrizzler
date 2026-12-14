class AddOnboardingStepToAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :accounts, :onboarding_step, :integer
  end
end
