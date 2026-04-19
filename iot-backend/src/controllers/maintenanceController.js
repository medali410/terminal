const MaintenanceOrder = require('../models/MaintenanceOrder');
const Machine = require('../models/Machine');

exports.createOrder = async (req, res) => {
    try {
        const order = new MaintenanceOrder(req.body);
        await order.save();

        // Optionally update machine status to MAINTENANCE
        await Machine.findByIdAndUpdate(req.body.machineId, { status: 'MAINTENANCE' });

        res.status(201).json(order);
    } catch (error) {
        res.status(400).json({ message: error.message });
    }
};

exports.getOrders = async (req, res) => {
    try {
        const query = {};
        if (req.query.technicianId) query.technicianId = req.query.technicianId;
        if (req.query.companyId) query.companyId = req.query.companyId;
        if (req.query.status) query.status = req.query.status;

        const orders = await MaintenanceOrder.find(query)
            .populate('machineId')
            .populate('technicianId', 'username email location')
            .sort({ createdAt: -1 });
        res.json(orders);
    } catch (error) {
        res.status(500).json({ message: error.message });
    }
};

exports.updateOrder = async (req, res) => {
    try {
        const { id } = req.params;
        const order = await MaintenanceOrder.findByIdAndUpdate(id, req.body, { new: true });

        // If status is being updated to COMPLETED, mark machine as RUNNING
        if (req.body.status === 'COMPLETED' && order) {
            await Machine.findByIdAndUpdate(order.machineId, { status: 'RUNNING' });
        }

        res.json(order);
    } catch (error) {
        res.status(400).json({ message: error.message });
    }
};

exports.updateOrderStatus = async (req, res) => {
    try {
        const { id } = req.params;
        const { status } = req.body;

        const order = await MaintenanceOrder.findByIdAndUpdate(id, { status }, { new: true });

        // If order is completed, maybe mark machine as RUNNING again
        if (status === 'COMPLETED' && order) {
            await Machine.findByIdAndUpdate(order.machineId, { status: 'RUNNING' });
        }

        res.json(order);
    } catch (error) {
        res.status(400).json({ message: error.message });
    }
};

exports.deleteOrder = async (req, res) => {
    try {
        await MaintenanceOrder.findByIdAndDelete(req.params.id);
        res.json({ message: 'Ordre supprimé' });
    } catch (error) {
        res.status(500).json({ message: error.message });
    }
};

exports.requestControl = async (req, res) => {
    try {
        const { machineId, companyId, technicianId, message, status } = req.body;
        console.log('[DEBUG] requestControl body:', req.body);

        const order = new MaintenanceOrder({
            machineId,
            companyId,
            technicianId: technicianId || undefined,
            description: message || `Demande de contrôle automatique (Machine ${status})`,
            priority: 'HIGH',
            status: technicianId ? 'IN_PROGRESS' : 'PENDING'
        });

        await order.save();

        // Update machine status to MAINTENANCE
        await Machine.findByIdAndUpdate(machineId, { status: 'MAINTENANCE' });

        console.log(`[NOTIFICATION] Demande de contrôle envoyée pour la machine ${machineId}${technicianId ? ` (Assignée au tech: ${technicianId})` : ''}`);

        res.status(201).json(order);
    } catch (error) {
        console.error('[CRITICAL] Maintenance Request Error:', error);
        res.status(400).json({ message: error.message });
    }
};
