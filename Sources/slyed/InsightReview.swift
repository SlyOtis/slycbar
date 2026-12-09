import AppKit
import SwiftUI

struct InsightReview: View {
	@ObservedObject var model: Model
	@ObservedObject var insight: Insight
	static let repeated: Set<String> = ["sequence", "chain"]

	func inspiration(_ finding: Insight.Finding) -> some View {
		VStack(alignment: .leading, spacing: 3) {
			if let items = insight.inspired[finding.id] {
				if items.isEmpty {
					Text("Nothing in the scout store matches " + Insight.words(finding) + ".").font(.system(size: 11)).foregroundStyle(Ink.dim)
				}
				ForEach(items) { item in
					VStack(alignment: .leading, spacing: 2) {
						HStack(spacing: 6) {
							Label(item.score >= 1000 ? String(format: "%.1fk", Double(item.score) / 1000) : "\(item.score)", systemImage: item.kind == "repo" ? "star.fill" : "arrow.up")
								.labelStyle(.titleAndIcon).font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.warn).fixedSize()
								.tip("\(item.score) " + (item.kind == "repo" ? "stars" : "points"))
							Text(item.title).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.tail)
							Text(item.description).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.tail).tip(item.description)
							Spacer(minLength: 2)
							Act(name: "safari", tip: "Open " + item.title + " in Slyb, return") { model.lookout.open(item) }
							if item.kind == "repo" || item.url.contains("github.com/") {
								Act(name: "doc.text.magnifyingglass", tip: "Analyse " + item.title + " now: shallow clone and a findings note against slycbar") { model.lookout.analyse(item) }
							}
						}
						ForEach(item.points("worth taking").prefix(2), id: \.self) { point in
							HStack(alignment: .firstTextBaseline, spacing: 8) {
								Text(point).font(.system(size: 11)).foregroundStyle(Ink.fg).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
								if model.lookout.taken.contains(item.ticket(point)) {
									Label("Taken", systemImage: "checkmark").font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.good).fixedSize().tip("Handed to slycbar as an order; its plan was made and its review opens in Slyed")
								} else {
									Pill(title: "Take in", on: false) { model.lookout.take(item, point) }.fixedSize().tip("Hand this point to slycbar as an order: slybar tasks plan makes the plan from the point, the repo and its url, and the review opens here")
								}
							}
							.padding(.leading, 12)
						}
					}
				}
			} else {
				HStack(spacing: 6) {
					ProgressView().controlSize(.small)
					Text("searching the scout store").font(.system(size: 11)).foregroundStyle(Ink.dim)
				}
			}
		}
		.padding(.leading, 18).padding(.vertical, 2)
	}

	func actions(_ finding: Insight.Finding) -> some View {
		let asked = insight.asked.contains(finding.id)
		let inspire = asked ? "Hide the inspiration for this finding" : "Inspiration: the items the scout store ranks highest for the words of this finding, a rated skill or tool to take instead of writing one"
		return HStack(spacing: 4) {
			Act(name: "binoculars", tip: inspire) { insight.inspire(finding) }
			if !finding.proposal.isEmpty {
				if insight.taken.contains(finding.id) {
					Label("Taken", systemImage: "checkmark").font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.good).fixedSize().tip("Handed to slycbar as an order; its plan was made and its review opens in Slyed")
				} else {
					Pill(title: "Take in", on: false) { insight.take(finding) }.fixedSize().tip("Hand the proposal to slycbar as an order: slybar tasks plan makes the plan from it and the review opens here")
				}
			}
		}
	}

	func row(_ finding: Insight.Finding, _ acting: Bool = true) -> some View {
		let spent = Insight.span(finding.seconds) + " · " + Insight.count(Int(finding.tokens)) + " tokens"
		let proposal = "proposal: " + finding.proposal + " " + finding.name + (finding.status == "new" ? "" : " · " + finding.status)
		return VStack(alignment: .leading, spacing: 2) {
			HStack(alignment: .firstTextBaseline, spacing: 6) {
				Text("×\(finding.count)").font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(Ink.warn).frame(minWidth: 34, alignment: .trailing)
					.tip("Seen \(finding.count) times in \(finding.sessions) sessions")
				Text(finding.title.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 12)).lineLimit(2).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading).tip(finding.title)
				Text(spent).font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize().tip("Time and tokens spent on it across \(finding.sessions) sessions")
				if acting {
					actions(finding)
				}
			}
			if !finding.proposal.isEmpty {
				Text(proposal).font(.system(size: 10.5)).foregroundStyle(Ink.accent).lineLimit(1).truncationMode(.middle).padding(.leading, 40)
					.tip(finding.path + "\n" + finding.code.split(separator: "\n").prefix(8).joined(separator: "\n"))
			}
			if acting, insight.asked.contains(finding.id) {
				inspiration(finding)
			}
		}
		.padding(.vertical, 2)
	}

	func group(_ title: String, _ list: [Insight.Finding]) -> some View {
		VStack(alignment: .leading, spacing: 1) {
			Text(title + " · \(list.count) findings · \(list.reduce(0) { $0 + $1.count }) times").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.top, 8).padding(.bottom, 2)
			ForEach(list.prefix(6)) { row($0) }
			if list.count > 6 {
				Text("\(list.count - 6) more").font(.system(size: 10)).foregroundStyle(Ink.dim).padding(.horizontal, 4)
			}
		}
	}

	func proposal(_ appraisal: Insight.Appraisal, _ one: Insight.Proposal) -> some View {
		HStack(alignment: .firstTextBaseline, spacing: 6) {
			Text(one.id).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(Ink.accent).lineLimit(1).fixedSize()
				.tip("The proposed revision of the " + one.role + " definition, kept beside the one in use until you accept or reject it")
			Text(one.code.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(2).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading).tip(one.code)
			if one.open {
				Verdict(accept: false, on: false, tip: "Reject " + one.id + ": slybar review process --reject, the " + one.role + " definition stays as it is") { insight.settle(appraisal, one, false) }
				Verdict(accept: true, on: false, tip: "Accept " + one.id + ": slybar review process --accept puts it as the next revision of the " + one.role + " definition") { insight.settle(appraisal, one, true) }
			} else {
				Text("settled").font(.system(size: 10)).foregroundStyle(Ink.dim).fixedSize().tip(one.id + " is accepted or rejected already")
			}
		}
		.padding(.leading, 40).padding(.vertical, 2)
	}

	func appraised(_ appraisal: Insight.Appraisal) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			Text(appraisal.subject + " " + appraisal.title + " · " + String(appraisal.at.prefix(16)).replacingOccurrences(of: "T", with: " ") + " · \(appraisal.runs) runs · \(appraisal.sessions) sessions · \(appraisal.findings.count) findings · \(appraisal.proposals.count) proposals · \(appraisal.drafts) drafts")
				.font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle).padding(.horizontal, 4).padding(.top, 8)
				.tip("Process review of " + appraisal.subject + " by " + appraisal.model + ", " + (appraisal.root as NSString).lastPathComponent)
			ForEach(Array(appraisal.wrong.enumerated()), id: \.offset) { _, line in
				HStack(alignment: .firstTextBaseline, spacing: 6) {
					Text("wrong").font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.bad).frame(minWidth: 34, alignment: .trailing)
					Text(line.label).font(.system(size: 12)).lineLimit(2).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading).tip(line.label)
					Text(line.value).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).fixedSize().tip("The run and the line of its trail that shows it")
				}
				.padding(.vertical, 1)
			}
			ForEach(appraisal.findings.prefix(6)) { row($0, false) }
			ForEach(appraisal.proposals) { proposal(appraisal, $0) }
		}
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 1) {
			if !insight.appraisals.isEmpty {
				Text("Process reviews of closed tasks and plans · \(insight.appraisals.count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.top, 4)
			}
			ForEach(insight.appraisals.prefix(8)) { appraised($0) }
			if insight.appraisals.count > 8 {
				Text("\(insight.appraisals.count - 8) more").font(.system(size: 10)).foregroundStyle(Ink.dim).padding(.horizontal, 4)
			}
			improving
		}
	}

	@ViewBuilder var improving: some View {
		if let pass = insight.pass {
			let found = pass.findings.filter { !InsightReview.repeated.contains($0.kind) }
			let kinds = Dictionary(grouping: found, by: \.kind).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
			VStack(alignment: .leading, spacing: 1) {
				HStack(spacing: 6) {
					Text("Run \(pass.id) of " + (pass.root as NSString).lastPathComponent + ", " + String(pass.at.prefix(16)).replacingOccurrences(of: "T", with: " ") + " · \(pass.transcripts) transcripts · \(pass.calls) tool calls").font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
					Spacer(minLength: 6)
					Pill(title: pass.review > 0 ? "Open as a review" : "Make a review", on: false) { insight.review() }.fixedSize()
						.tip(pass.review > 0 ? "Open review \(pass.review), the proposals of this run, in Slyed" : "slybar improve --plan: reads the transcripts again, stores a new run and opens its proposals as a review")
				}
				.padding(.horizontal, 4)
				group("Repeated sequences", pass.findings.filter { InsightReview.repeated.contains($0.kind) })
				ForEach(kinds, id: \.key) { group($0.key, $0.value) }
			}
		} else if insight.appraisals.isEmpty {
			Text("No improve run or process review is recorded" + (insight.project.isEmpty ? "." : " for this project.") + " slybar improve reads the transcripts, once a day when the project turns it on, and slybar review process reviews a closed task or plan.").font(.system(size: 12)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.vertical, 2)
		}
	}
}
