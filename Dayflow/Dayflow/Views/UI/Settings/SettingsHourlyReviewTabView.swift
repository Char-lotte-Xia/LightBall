import Foundation
import SwiftUI

struct SettingsHourlyReviewTabView: View {
  @ObservedObject var scheduler: HourlyReviewScheduler
  @ObservedObject private var linkScheduler = ImportantLinkDigestScheduler.shared

  var body: some View {
    VStack(alignment: .leading, spacing: SettingsStyle.sectionSpacing) {
      scheduleSection
      importantLinksSection
      researchSection
    }
  }

  private var importantLinksSection: some View {
    SettingsSection(
      title: String(localized: "Important links"),
      subtitle: String(localized: "Archive reading material and organize it into a nightly digest.")
    ) {
      VStack(alignment: .leading, spacing: 0) {
        SettingsRow(
          label: String(localized: "Nightly digest"),
          subtitle: String(localized: "Organize new links every night at 9:00 PM."))
        {
          SettingsToggle(isOn: $linkScheduler.isEnabled)
        }

        SettingsRow(
          label: String(localized: "Link inbox"),
          subtitle: String(localized: "Review archived links or organize them now."),
          showsDivider: false)
        {
          SettingsSecondaryButton(
            title: String(localized: "Open"),
            systemImage: "link.badge.plus",
            action: { ImportantLinkPanelController.shared.show() })
        }
      }
    }
  }

  private var scheduleSection: some View {
    SettingsSection(
      title: String(localized: "Activity check-ins"),
      subtitle: String(
        localized: "Confirm or correct the activity Dayflow inferred from your timeline.")
    ) {
      VStack(alignment: .leading, spacing: 0) {
        SettingsRow(
          label: String(localized: "Reminders"),
          subtitle: String(localized: "Show a macOS notification when a check-in is due.")
        ) {
          SettingsToggle(isOn: $scheduler.isEnabled)
        }

        SettingsRow(label: String(localized: "Frequency")) {
          Picker("Frequency", selection: $scheduler.intervalMinutes) {
            ForEach(HourlyReviewScheduler.allowedIntervals, id: \.self) { minutes in
              Text(String(localized: "\(minutes) minutes")).tag(minutes)
            }
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .frame(width: 240)
        }

        SettingsRow(
          label: String(localized: "Active hours"),
          subtitle: String(localized: "No scheduled check-ins outside this window."),
          showsDivider: false
        ) {
          HStack(spacing: 8) {
            hourPicker(selection: $scheduler.activeStartHour)
            Text("-")
              .foregroundColor(SettingsStyle.secondary)
            hourPicker(selection: $scheduler.activeEndHour)
          }
        }
      }
    }
  }

  private var researchSection: some View {
    SettingsSection(
      title: String(localized: "Research projects"),
      subtitle: String(
        localized: "Comma-separated project names appear as quick choices in check-ins.")
    ) {
      VStack(alignment: .leading, spacing: 14) {
        TextField(
          String(localized: "VideoGen, WAM, Paper reading"),
          text: $scheduler.projectSuggestionsText
        )
        .textFieldStyle(.roundedBorder)

        SettingsSecondaryButton(
          title: String(localized: "Open check-in"),
          systemImage: "clock.badge.checkmark",
          action: scheduler.promptNow
        )
      }
      .padding(.vertical, 14)
    }
  }

  private func hourPicker(selection: Binding<Int>) -> some View {
    Picker("Hour", selection: selection) {
      ForEach(HourlyReviewScheduler.hours, id: \.self) { hour in
        Text(String(format: "%02d:00", hour)).tag(hour)
      }
    }
    .pickerStyle(.menu)
    .labelsHidden()
    .frame(width: 88)
  }
}
