// SPDX-FileCopyrightText: 2025 Nextcloud GmbH
// SPDX-License-Identifier: GPL-3.0-or-later

import UIKit

extension UIViewController {
    /// Presents full screen with a push-like slide from the right, matching the editors' swipe-back gesture.
    func presentWithSlide(_ viewController: UIViewController) {
        // Must stay .fullScreen: with .custom the presenter's view is not part of the transition.
        viewController.modalPresentationStyle = .fullScreen
        viewController.transitioningDelegate = HorizontalSlideTransition.shared
        present(viewController, animated: true)
    }
}

/// Shared because `transitioningDelegate` is weak.
final class HorizontalSlideTransition: NSObject, UIViewControllerTransitioningDelegate {
    static let shared = HorizontalSlideTransition()

    func animationController(forPresented presented: UIViewController,
                             presenting: UIViewController,
                             source: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        HorizontalSlideAnimator(isPresenting: true)
    }

    func animationController(forDismissed dismissed: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        HorizontalSlideAnimator(isPresenting: false)
    }
}

private final class HorizontalSlideAnimator: NSObject, UIViewControllerAnimatedTransitioning {

    private let isPresenting: Bool

    init(isPresenting: Bool) {
        self.isPresenting = isPresenting
    }

    func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval {
        0.35
    }

    func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {
        let containerView = transitionContext.containerView
        guard let fromView = transitionContext.view(forKey: .from),
              let toView = transitionContext.view(forKey: .to) else {
            transitionContext.completeTransition(false)
            return
        }

        let width = containerView.bounds.width
        let destinationView = isPresenting ? toView : fromView
        let sourceView = isPresenting ? fromView : toView

        if isPresenting {
            destinationView.frame = containerView.bounds.offsetBy(dx: width, dy: 0)
            containerView.addSubview(destinationView)
        } else {
            containerView.insertSubview(sourceView, belowSubview: destinationView)
        }

        UIView.animate(withDuration: transitionDuration(using: transitionContext),
                       delay: 0,
                       options: [.curveEaseOut]) {
            destinationView.frame = self.isPresenting
                ? containerView.bounds
                : containerView.bounds.offsetBy(dx: width, dy: 0)
            sourceView.frame = self.isPresenting
                ? containerView.bounds.offsetBy(dx: -width * 0.25, dy: 0)
                : containerView.bounds
        } completion: { finished in
            let completed = finished && !transitionContext.transitionWasCancelled
            if !completed {
                sourceView.frame = containerView.bounds
            }
            transitionContext.completeTransition(completed)
        }
    }
}
