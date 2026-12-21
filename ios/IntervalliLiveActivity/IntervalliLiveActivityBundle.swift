import ActivityKit
import SwiftUI
import WidgetKit

@main
struct IntervalliLiveActivityBundle: WidgetBundle {
  var body: some Widget {
    IntervalliLiveActivity()
  }
}

struct IntervalliLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: IntervalliAttributes.self) { context in
      IntervalliLockScreenView(context: context)
        .activityBackgroundTint(Color.black.opacity(0.65))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label(context.state.nomeIntervallo, systemImage: "timer")
            .font(.headline)
            .lineLimit(1)
        }
        DynamicIslandExpandedRegion(.trailing) {
          IntervalliCountdownView(state: context.state)
            .font(.title3.monospacedDigit())
        }
        DynamicIslandExpandedRegion(.bottom) {
          if let prossimo = context.state.nomeProssimo {
            Text("Prossimo: \(prossimo) · \(formataDurata(context.state.durataProssimoSecondi))")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
      } compactLeading: {
        Image(systemName: context.state.inPausa ? "pause.circle" : "timer")
      } compactTrailing: {
        IntervalliCountdownView(state: context.state)
          .font(.caption.monospacedDigit())
          .frame(width: 44)
      } minimal: {
        IntervalliCountdownView(state: context.state)
          .font(.caption2.monospacedDigit())
      }
    }
  }
}

struct IntervalliLockScreenView: View {
  let context: ActivityViewContext<IntervalliAttributes>

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline) {
        Text(context.state.nomeIntervallo)
          .font(.headline)
          .lineLimit(1)
        Spacer()
        IntervalliCountdownView(state: context.state)
          .font(.title2.monospacedDigit())
      }
      if !context.state.inPausa && !context.state.inAttesa {
        ProgressView(
          timerInterval: context.state.inizioIntervallo...context.state.fineIntervallo,
          countsDown: false
        )
        .progressViewStyle(.linear)
      }
      HStack {
        if context.state.inPausa {
          Text("In pausa")
            .font(.caption)
            .foregroundStyle(.secondary)
        } else if context.state.inAttesa {
          Text("La sessione sta per iniziare")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        Spacer()
        if let prossimo = context.state.nomeProssimo {
          Text("Prossimo: \(prossimo) · \(formataDurata(context.state.durataProssimoSecondi))")
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
    }
    .padding(12)
  }
}

/// Conto alla rovescia che avanza da solo grazie a timerInterval:
/// in pausa mostra invece il tempo rimanente fermo.
struct IntervalliCountdownView: View {
  let state: IntervalliAttributes.ContentState

  var body: some View {
    if state.inPausa {
      Text(formataSecondi(state.rimanenteSecondi))
    } else if state.inAttesa {
      Text(timerInterval: Date()...state.inizioIntervallo, countsDown: true)
    } else {
      Text(
        timerInterval: state.inizioIntervallo...state.fineIntervallo,
        countsDown: true
      )
    }
  }
}

func formataSecondi(_ secondi: Int) -> String {
  let totale = max(0, secondi)
  return String(format: "%d:%02d", totale / 60, totale % 60)
}

func formataDurata(_ secondi: Int?) -> String {
  guard let secondi else { return "" }
  if secondi < 60 { return "\(secondi) s" }
  if secondi % 60 == 0 { return "\(secondi / 60) min" }
  return "\(secondi / 60) min \(secondi % 60) s"
}
